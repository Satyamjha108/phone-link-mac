package com.phonelink.mac

import android.os.Build
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.KeyFactory
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.spec.X509EncodedKeySpec
import java.util.concurrent.atomic.AtomicLong
import javax.crypto.Cipher
import javax.crypto.KeyAgreement
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * Zero-dependency AES-256-GCM + HKDF-SHA256 framed channel matching macOS `SecureChannel.swift`.
 *
 * Frame layout: `[4-byte big-endian length][12-byte nonce][ciphertext][16-byte GCM tag]`
 * Nonce layout: `[4-byte direction tag][8-byte big-endian strictly increasing counter]`
 */
class SecureChannelV2(keyBytes: ByteArray, isServer: Boolean) {
    data class SessionKeys(
        val control: ByteArray,
        val audio: ByteArray,
        val files: ByteArray,
        val mirror: ByteArray
    )

    enum class ChannelKind(val info: String) {
        CONTROL("phonelink-v2-control"),
        AUDIO("phonelink-v2-audio"),
        FILES("phonelink-v2-files"),
        MIRROR("phonelink-v2-mirror")
    }

    companion object {
        const val PROTOCOL_VERSION = 2
        const val NONCE_LENGTH = 12
        const val TAG_LENGTH_BYTES = 16
        const val TAG_LENGTH_BITS = 128
        const val HEADER_LENGTH = 4
        const val MAX_FRAME_PAYLOAD_BYTES = 16 * 1024 * 1024

        private const val DIR_SERVER_TO_CLIENT = 0x4D414301
        private const val DIR_CLIENT_TO_SERVER = 0x50454501

        // ASN.1 SubjectPublicKeyInfo prefix for raw 32-byte X25519 public keys (RFC 8410).
        private val X25519_SPKI_PREFIX = byteArrayOf(
            0x30, 0x2A, 0x30, 0x05, 0x06, 0x03, 0x2B, 0x65, 0x6E, 0x03, 0x21, 0x00
        )

        /** True when the Android runtime provides built-in `XDH` (X25519) key agreement (API 33+). */
        fun supportsNativeX25519(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU

        /** Generates an ephemeral X25519 keypair (requires API 33+). */
        fun generateKeyPair(): KeyPair {
            check(supportsNativeX25519()) { "Native X25519 requires Android 13 (API 33)+" }
            val kpg = KeyPairGenerator.getInstance("XDH")
            return kpg.generateKeyPair()
        }

        /** Extracts the raw 32-byte X25519 public key for wire exchange with macOS/Windows. */
        fun rawPublicKeyBytes(keyPair: KeyPair): ByteArray {
            val encoded = keyPair.public.encoded
            require(encoded.size == X25519_SPKI_PREFIX.size + 32) { "Unexpected X25519 SPKI encoding" }
            return encoded.copyOfRange(X25519_SPKI_PREFIX.size, encoded.size)
        }

        /** Computes the 32-byte X25519 shared secret from a local keypair and peer raw 32-byte key. */
        fun computeSharedSecret(keyPair: KeyPair, peerRawPublicKey: ByteArray): ByteArray {
            check(supportsNativeX25519()) { "Native X25519 requires Android 13 (API 33)+" }
            require(peerRawPublicKey.size == 32) { "Peer X25519 public key must be 32 bytes" }
            val spki = X25519_SPKI_PREFIX + peerRawPublicKey
            val peerKey = KeyFactory.getInstance("XDH").generatePublic(X509EncodedKeySpec(spki))
            val ka = KeyAgreement.getInstance("XDH")
            ka.init(keyPair.private)
            ka.doPhase(peerKey, true)
            return ka.generateSecret()
        }

        /** RFC 5869 HKDF-SHA256 deriving a 32-byte per-channel key. */
        fun deriveChannelKey(sharedSecret: ByteArray, pin: String, channel: ChannelKind): ByteArray {
            val salt = "phonelink-v2-salt:$pin".toByteArray(Charsets.UTF_8)
            val info = channel.info.toByteArray(Charsets.UTF_8)

            val prk = hmacSha256(salt, sharedSecret)
            val expandInput = ByteArray(info.size + 1)
            System.arraycopy(info, 0, expandInput, 0, info.size)
            expandInput[info.size] = 0x01
            return hmacSha256(prk, expandInput)
        }

        /** Derives all four distinct 256-bit channel keys for a Phone Link v2 session. */
        fun deriveAllChannelKeys(sharedSecret: ByteArray, pin: String): SessionKeys = SessionKeys(
            control = deriveChannelKey(sharedSecret, pin, ChannelKind.CONTROL),
            audio = deriveChannelKey(sharedSecret, pin, ChannelKind.AUDIO),
            files = deriveChannelKey(sharedSecret, pin, ChannelKind.FILES),
            mirror = deriveChannelKey(sharedSecret, pin, ChannelKind.MIRROR)
        )

        /** Reads one complete length-prefixed binary frame from a stream (returns null on EOF). */
        fun readFrame(input: java.io.InputStream): ByteArray? {
            val header = ByteArray(HEADER_LENGTH)
            if (!readFully(input, header, 0, HEADER_LENGTH)) return null
            val bodyLength = ByteBuffer.wrap(header).order(ByteOrder.BIG_ENDIAN).int
            val minBody = NONCE_LENGTH + TAG_LENGTH_BYTES
            val maxBody = NONCE_LENGTH + MAX_FRAME_PAYLOAD_BYTES + TAG_LENGTH_BYTES
            require(bodyLength in minBody..maxBody) { "Invalid frame body length: $bodyLength" }
            val frame = ByteArray(HEADER_LENGTH + bodyLength)
            System.arraycopy(header, 0, frame, 0, HEADER_LENGTH)
            if (!readFully(input, frame, HEADER_LENGTH, bodyLength)) return null
            return frame
        }

        private fun readFully(input: java.io.InputStream, buf: ByteArray, off: Int, len: Int): Boolean {
            var pos = 0
            while (pos < len) {
                val n = input.read(buf, off + pos, len - pos)
                if (n < 0) return false
                pos += n
            }
            return true
        }

        private fun hmacSha256(key: ByteArray, data: ByteArray): ByteArray {
            val mac = Mac.getInstance("HmacSHA256")
            mac.init(SecretKeySpec(key, "HmacSHA256"))
            return mac.doFinal(data)
        }
    }

    private val keySpec: SecretKeySpec
    private val sendDirection: Int = if (isServer) DIR_SERVER_TO_CLIENT else DIR_CLIENT_TO_SERVER
    private val receiveDirection: Int = if (isServer) DIR_CLIENT_TO_SERVER else DIR_SERVER_TO_CLIENT
    private val sendCounter = AtomicLong(0L)
    @Volatile private var highestReceivedCounter: Long? = null
    private val receiveLock = Any()

    init {
        require(keyBytes.size == 32) { "AES-256 key must be 32 bytes" }
        keySpec = SecretKeySpec(keyBytes, "AES")
    }

    fun sealFrame(plaintext: ByteArray, aad: ByteArray = ByteArray(0)): ByteArray {
        require(plaintext.size <= MAX_FRAME_PAYLOAD_BYTES) { "Frame payload too large" }
        val counter = sendCounter.getAndIncrement()
        val nonce = makeNonce(sendDirection, counter)

        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, keySpec, GCMParameterSpec(TAG_LENGTH_BITS, nonce))
        if (aad.isNotEmpty()) cipher.updateAAD(aad)
        val ciphertextAndTag = cipher.doFinal(plaintext)

        val bodyLength = NONCE_LENGTH + ciphertextAndTag.size
        val out = ByteBuffer.allocate(HEADER_LENGTH + bodyLength).order(ByteOrder.BIG_ENDIAN)
        out.putInt(bodyLength)
        out.put(nonce)
        out.put(ciphertextAndTag)
        return out.array()
    }

    fun openFrame(frame: ByteArray, aad: ByteArray = ByteArray(0)): ByteArray {
        require(frame.size >= HEADER_LENGTH + NONCE_LENGTH + TAG_LENGTH_BYTES) { "Invalid frame length" }
        val buf = ByteBuffer.wrap(frame).order(ByteOrder.BIG_ENDIAN)
        val bodyLength = buf.int
        require(bodyLength == frame.size - HEADER_LENGTH) { "Mismatched frame length" }

        val nonce = ByteArray(NONCE_LENGTH)
        buf.get(nonce)
        val nonceBuf = ByteBuffer.wrap(nonce).order(ByteOrder.BIG_ENDIAN)
        val direction = nonceBuf.int
        val counter = nonceBuf.long
        require(direction == receiveDirection) { "Invalid frame direction" }

        synchronized(receiveLock) {
            val prev = highestReceivedCounter
            require(prev == null || counter > prev) { "Replay frame detected" }
        }

        val ciphertextAndTag = ByteArray(bodyLength - NONCE_LENGTH)
        buf.get(ciphertextAndTag)

        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, keySpec, GCMParameterSpec(TAG_LENGTH_BITS, nonce))
        if (aad.isNotEmpty()) cipher.updateAAD(aad)
        val plaintext = cipher.doFinal(ciphertextAndTag)

        synchronized(receiveLock) {
            highestReceivedCounter = counter
        }
        return plaintext
    }

    private fun makeNonce(direction: Int, counter: Long): ByteArray {
        return ByteBuffer.allocate(NONCE_LENGTH)
            .order(ByteOrder.BIG_ENDIAN)
            .putInt(direction)
            .putLong(counter)
            .array()
    }
}
