import Foundation
import CryptoKit

/// Logical stream channel for Phone Link v2 encrypted transport.
public enum SecureChannelKind: String, CaseIterable, Sendable {
    case control = "phonelink-v2-control"
    case audio = "phonelink-v2-audio"
    case files = "phonelink-v2-files"
    case mirror = "phonelink-v2-mirror"
}

/// Derived 256-bit per-port AES keys for a negotiated Phone Link v2 session.
public struct SecureSessionKeys: Sendable, Equatable {
    public let control: Data
    public let audio: Data
    public let files: Data
    public let mirror: Data

    public init(control: Data, audio: Data, files: Data, mirror: Data) {
        self.control = control
        self.audio = audio
        self.files = files
        self.mirror = mirror
    }
}

public enum SecureChannelError: Error, Equatable, Sendable {
    case invalidKeyLength
    case invalidFrameLength
    case replayDetected
    case authenticationFailed
    case payloadTooLarge
}

/// Zero-dependency AES-256-GCM + HKDF-SHA256 framed channel for Phone Link v2.
///
/// Wire frame layout:
/// `[4-byte big-endian frame length][12-byte nonce][ciphertext][16-byte GCM tag]`
/// where `frame length` equals `12 + ciphertext.count + 16`.
///
/// Nonce format (12 bytes):
/// `[4-byte direction tag][8-byte big-endian strictly increasing counter]`
/// Direction tag: `0x4D414301` (Mac -> Peer) or `0x50454501` (Peer -> Mac).
public final class SecureChannel: @unchecked Sendable {
    public static let protocolVersion = 2
    public static let nonceLength = 12
    public static let tagLength = 16
    public static let headerLength = 4
    public static let maxFramePayloadBytes = 16 * 1024 * 1024 // 16 MiB

    private let key: SymmetricKey
    private let sendDirection: UInt32
    private let receiveDirection: UInt32
    private var sendCounter: UInt64 = 0
    private var highestReceivedCounter: UInt64?
    private let lock = NSLock()

    public init(keyData: Data, isServer: Bool) throws {
        guard keyData.count == 32 else {
            throw SecureChannelError.invalidKeyLength
        }
        self.key = SymmetricKey(data: keyData)
        // Distinct direction tags prevent reflection attacks across a shared key.
        self.sendDirection = isServer ? 0x4D41_4301 : 0x5045_4501
        self.receiveDirection = isServer ? 0x5045_4501 : 0x4D41_4301
    }

    /// Derives a unique 256-bit AES key for a specific Phone Link channel using HKDF-SHA256.
    public static func deriveChannelKey(
        sharedSecret: Data,
        pin: String,
        channel: SecureChannelKind
    ) -> Data {
        let inputKey = SymmetricKey(data: sharedSecret)
        let salt = Data("phonelink-v2-salt:\(pin)".utf8)
        let info = Data(channel.rawValue.utf8)
        let derived = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: inputKey,
            salt: salt,
            info: info,
            outputByteCount: 32
        )
        return derived.withUnsafeBytes { Data($0) }
    }

    /// Generates an ephemeral X25519 keypair for Phone Link v2 pairing key agreement.
    public static func generateKeyPair() -> Curve25519.KeyAgreement.PrivateKey {
        Curve25519.KeyAgreement.PrivateKey()
    }

    /// Computes a 32-byte X25519 shared secret from a local private key and peer raw public key.
    public static func computeSharedSecret(
        privateKey: Curve25519.KeyAgreement.PrivateKey,
        peerPublicKeyData: Data
    ) throws -> Data {
        guard peerPublicKeyData.count == 32 else {
            throw SecureChannelError.invalidKeyLength
        }
        let peerPublicKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: peerPublicKeyData)
        let shared = try privateKey.sharedSecretFromKeyAgreement(with: peerPublicKey)
        return shared.withUnsafeBytes { Data($0) }
    }

    /// Encrypts plaintext into a length-prefixed AES-256-GCM frame with optional AAD.
    public func sealFrame(_ plaintext: Data, authenticating aad: Data = Data()) throws -> Data {
        guard plaintext.count <= Self.maxFramePayloadBytes else {
            throw SecureChannelError.payloadTooLarge
        }

        lock.lock()
        let counter = sendCounter
        sendCounter &+= 1
        lock.unlock()

        let nonceData = Self.makeNonce(direction: sendDirection, counter: counter)
        let nonce = try AES.GCM.Nonce(data: nonceData)
        let sealed = try AES.GCM.seal(plaintext, using: key, nonce: nonce, authenticating: aad)

        let bodyLength = Self.nonceLength + sealed.ciphertext.count + Self.tagLength
        var lengthBE = UInt32(bodyLength).bigEndian

        var frame = Data(capacity: Self.headerLength + bodyLength)
        withUnsafeBytes(of: &lengthBE) { frame.append(contentsOf: $0) }
        frame.append(nonceData)
        frame.append(sealed.ciphertext)
        frame.append(sealed.tag)
        return frame
    }

    /// Decrypts a single length-prefixed AES-256-GCM frame and rejects replays or tampering.
    public func openFrame(_ frame: Data, authenticating aad: Data = Data()) throws -> Data {
        guard frame.count >= Self.headerLength + Self.nonceLength + Self.tagLength else {
            throw SecureChannelError.invalidFrameLength
        }

        let bodyLength = frame.prefix(Self.headerLength).withUnsafeBytes { raw -> Int in
            Int(raw.loadUnaligned(as: UInt32.self).bigEndian)
        }
        guard bodyLength == frame.count - Self.headerLength else {
            throw SecureChannelError.invalidFrameLength
        }

        let body = frame.dropFirst(Self.headerLength)
        let nonceData = Data(body.prefix(Self.nonceLength))
        let rest = body.dropFirst(Self.nonceLength)
        guard rest.count >= Self.tagLength else {
            throw SecureChannelError.invalidFrameLength
        }

        let (direction, counter) = Self.parseNonce(nonceData)
        guard direction == receiveDirection else {
            throw SecureChannelError.authenticationFailed
        }

        lock.lock()
        if let prev = highestReceivedCounter, counter <= prev {
            lock.unlock()
            throw SecureChannelError.replayDetected
        }
        lock.unlock()

        let ciphertext = Data(rest.dropLast(Self.tagLength))
        let tag = Data(rest.suffix(Self.tagLength))

        let nonce = try AES.GCM.Nonce(data: nonceData)
        let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
        let plaintext: Data
        do {
            plaintext = try AES.GCM.open(box, using: key, authenticating: aad)
        } catch {
            throw SecureChannelError.authenticationFailed
        }

        lock.lock()
        highestReceivedCounter = counter
        lock.unlock()
        return plaintext
    }

    /// Derives all four distinct 256-bit channel keys for a Phone Link v2 session.
    public static func deriveAllChannelKeys(sharedSecret: Data, pin: String) -> SecureSessionKeys {
        SecureSessionKeys(
            control: deriveChannelKey(sharedSecret: sharedSecret, pin: pin, channel: .control),
            audio: deriveChannelKey(sharedSecret: sharedSecret, pin: pin, channel: .audio),
            files: deriveChannelKey(sharedSecret: sharedSecret, pin: pin, channel: .files),
            mirror: deriveChannelKey(sharedSecret: sharedSecret, pin: pin, channel: .mirror)
        )
    }

    /// Extracts one complete length-prefixed frame from a TCP stream buffer without consuming partial data.
    /// Throws `invalidFrameLength` if the declared body length is below the minimum or exceeds the safety cap.
    public static func extractNextFrame(from buffer: inout Data) throws -> Data? {
        guard buffer.count >= headerLength else { return nil }
        let bodyLength = buffer.prefix(headerLength).withUnsafeBytes { raw -> Int in
            Int(raw.loadUnaligned(as: UInt32.self).bigEndian)
        }
        let minBody = nonceLength + tagLength
        let maxBody = nonceLength + maxFramePayloadBytes + tagLength
        guard bodyLength >= minBody, bodyLength <= maxBody else {
            buffer.removeAll()
            throw SecureChannelError.invalidFrameLength
        }
        let totalLength = headerLength + bodyLength
        guard buffer.count >= totalLength else { return nil }
        let frame = buffer.subdata(in: 0..<totalLength)
        buffer.removeSubrange(0..<totalLength)
        return frame
    }

    private static func makeNonce(direction: UInt32, counter: UInt64) -> Data {
        var dirBE = direction.bigEndian
        var ctrBE = counter.bigEndian
        var nonce = Data(capacity: nonceLength)
        withUnsafeBytes(of: &dirBE) { nonce.append(contentsOf: $0) }
        withUnsafeBytes(of: &ctrBE) { nonce.append(contentsOf: $0) }
        return nonce
    }

    private static func parseNonce(_ data: Data) -> (UInt32, UInt64) {
        let dir = data.prefix(4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).bigEndian }
        let ctr = data.dropFirst(4).prefix(8).withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).bigEndian }
        return (dir, ctr)
    }
}
