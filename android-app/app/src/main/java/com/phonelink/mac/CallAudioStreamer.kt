package com.phonelink.mac

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.util.Base64
import android.util.Log
import java.io.InputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.atomic.AtomicBoolean

object CallAudioStreamer {
    private const val TAG = "CallAudioStreamer"
    private const val SAMPLE_RATE = 16_000
    private const val AUDIO_PORT = 48722

    private val running = AtomicBoolean(false)
    private var socket: Socket? = null
    @Volatile private var activeAudioTrack: AudioTrack? = null

    fun feedIncomingAudio(pcmBytes: ByteArray) {
        if (!running.get() || pcmBytes.isEmpty()) return
        runCatching {
            activeAudioTrack?.write(pcmBytes, 0, pcmBytes.size)
        }
    }

    @SuppressLint("MissingPermission")
    fun start(context: Context, host: String) {
        if (running.getAndSet(true)) return
        val appContext = context.applicationContext

        Thread {
            var audioRecord: AudioRecord? = null
            var audioTrack: AudioTrack? = null
            val audioManager = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val usePrivilegedRootPath = RootHelper.hasCaptureAudioOutput(appContext) && RootHelper.hasCachedRoot(appContext)

            try {
                // Keep cellular calls in MODE_IN_CALL (never force MODE_IN_COMMUNICATION during
                // a live SIM call, otherwise AudioPolicyManager won't route to Telephony Tx).
                val previousMode = audioManager.mode
                if (usePrivilegedRootPath) {
                    RootHelper.setInCallMusicUplink(true)
                    if (previousMode != AudioManager.MODE_IN_CALL) {
                        audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
                    }
                } else {
                    audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
                    @Suppress("DEPRECATION")
                    if (!audioManager.isBluetoothScoOn && !audioManager.isBluetoothA2dpOn) {
                        audioManager.isSpeakerphoneOn = true
                    }
                }

                // Try Wi-Fi TCP audio port 48722 if host is present; otherwise use Bluetooth RFCOMM fallback
                var connectedSock: Socket? = null
                if (host.isNotEmpty()) {
                    for (attempt in 1..3) {
                        if (!running.get()) break
                        try {
                            val s = Socket()
                            s.connect(InetSocketAddress(host, AUDIO_PORT), 1200)
                            connectedSock = s
                            break
                        } catch (_: Exception) {
                            Thread.sleep(200)
                        }
                    }
                }
                socket = connectedSock

                val recBufSize = AudioRecord.getMinBufferSize(
                    SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT
                ).coerceAtLeast(1280)

                val sources = listOf(
                    "VOICE_CALL" to MediaRecorder.AudioSource.VOICE_CALL,
                    "VOICE_DOWNLINK" to MediaRecorder.AudioSource.VOICE_DOWNLINK,
                    "VOICE_COMMUNICATION" to MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                    "MIC" to MediaRecorder.AudioSource.MIC
                )
                var chosenSourceName = "NONE"
                for ((name, src) in sources) {
                    val candidate = runCatching {
                        val r = AudioRecord(
                            src,
                            SAMPLE_RATE,
                            AudioFormat.CHANNEL_IN_MONO,
                            AudioFormat.ENCODING_PCM_16BIT,
                            recBufSize
                        )
                        if (r.state == AudioRecord.STATE_INITIALIZED) r else {
                            r.release()
                            null
                        }
                    }.getOrNull()
                    if (candidate != null) {
                        audioRecord = candidate
                        chosenSourceName = name
                        break
                    }
                }
                val activeRecord = audioRecord ?: throw IllegalStateException("AudioRecord unavailable")

                val playBufSize = AudioTrack.getMinBufferSize(
                    SAMPLE_RATE,
                    AudioFormat.CHANNEL_OUT_MONO,
                    AudioFormat.ENCODING_PCM_16BIT
                ).coerceAtLeast(1280)

                val attrsBuilder = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                if (usePrivilegedRootPath) {
                    // Set hidden AudioAttributes.FLAG_BYPASS_INTERRUPTION / AUDIO_OUTPUT_FLAG_INCALL_MUSIC
                    // via reflection so AudioPolicyManager routes directly to `incall_music_uplink` -> Telephony Tx.
                    runCatching {
                        val field = attrsBuilder.javaClass.getDeclaredField("mFlags")
                        field.isAccessible = true
                        val cur = field.getInt(attrsBuilder)
                        field.setInt(attrsBuilder, cur or 0x10000)
                    }.onFailure {
                        Log.w(TAG, "Unable to set INCALL_MUSIC flag: ${it.message}")
                    }
                    // Also try the public-hidden addBundle/setInternalCapturePreset or voice_tx tag.
                    runCatching {
                        val method = attrsBuilder.javaClass.getMethod("addTag", String::class.java)
                        method.invoke(attrsBuilder, "VX_AOSP_SAMPLES=incall_music_uplink")
                    }
                }
                val audioAttrs = attrsBuilder.build()

                audioTrack = AudioTrack.Builder()
                    .setAudioAttributes(audioAttrs)
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(SAMPLE_RATE)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(playBufSize)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .build()

                activeAudioTrack = audioTrack
                var telephonyRouted = false
                if (usePrivilegedRootPath) {
                    val telephonyOut = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                        .firstOrNull { it.type == AudioDeviceInfo.TYPE_TELEPHONY }
                    if (telephonyOut != null) {
                        telephonyRouted = audioTrack.setPreferredDevice(telephonyOut)
                        Log.i(TAG, "setPreferredDevice(TYPE_TELEPHONY id=${telephonyOut.id}) -> $telephonyRouted")
                    } else {
                        Log.w(TAG, "No TYPE_TELEPHONY output device reported")
                    }
                }
                activeRecord.startRecording()
                audioTrack.play()

                if (connectedSock != null) {
                    val modeTag = if (usePrivilegedRootPath) {
                        if (telephonyRouted) "ROOT $chosenSourceName + Telephony Tx" else "ROOT $chosenSourceName (no Telephony Tx)"
                    } else {
                        chosenSourceName
                    }
                    PhoneLinkClient.notifyExternalStatus("Call audio active via Wi-Fi ($modeTag)")
                    val outStream: OutputStream = connectedSock.getOutputStream()
                    val inStream: InputStream = connectedSock.getInputStream()
                    val audioCh = PhoneLinkClient.sessionKeys?.audio?.let { SecureChannelV2(it, isServer = false) }

                    val playerThread = Thread {
                        val buf = ByteArray(640)
                        try {
                            while (running.get()) {
                                if (audioCh != null) {
                                    val frame = SecureChannelV2.readFrame(inStream) ?: break
                                    val pcm = audioCh.openFrame(frame)
                                    audioTrack.write(pcm, 0, pcm.size)
                                } else {
                                    val read = inStream.read(buf)
                                    if (read <= 0) break
                                    audioTrack.write(buf, 0, read)
                                }
                            }
                        } catch (_: Exception) {
                        }
                    }
                    playerThread.start()

                    val recBuf = ByteArray(640)
                    while (running.get()) {
                        val read = activeRecord.read(recBuf, 0, recBuf.size)
                        if (read > 0) {
                            if (audioCh != null) {
                                outStream.write(audioCh.sealFrame(recBuf.copyOf(read)))
                            } else {
                                outStream.write(recBuf, 0, read)
                            }
                            outStream.flush()
                        }
                    }
                } else {
                    PhoneLinkClient.notifyExternalStatus("Call audio active via Bluetooth ($chosenSourceName)")
                    val recBuf = ByteArray(1280)
                    while (running.get()) {
                        val read = activeRecord.read(recBuf, 0, recBuf.size)
                        if (read > 0) {
                            val b64 = Base64.encodeToString(recBuf, 0, read, Base64.NO_WRAP)
                            PhoneLinkClient.sendJsonLine(Protocol.btAudioChunk(b64))
                        }
                    }
                }
            } catch (e: Exception) {
                Log.w(TAG, "Audio stream ended: ${e.message}")
            } finally {
                running.set(false)
                activeAudioTrack = null
                runCatching { audioRecord?.stop(); audioRecord?.release() }
                runCatching { audioTrack?.stop(); audioTrack?.release() }
                runCatching { socket?.close() }
                socket = null
                if (usePrivilegedRootPath) {
                    RootHelper.setInCallMusicUplink(false)
                }
                if (audioManager.mode != AudioManager.MODE_IN_CALL) {
                    audioManager.mode = AudioManager.MODE_NORMAL
                }
            }
        }.start()
    }

    fun stop() {
        running.set(false)
        activeAudioTrack = null
        runCatching { socket?.close() }
        socket = null
    }
}
