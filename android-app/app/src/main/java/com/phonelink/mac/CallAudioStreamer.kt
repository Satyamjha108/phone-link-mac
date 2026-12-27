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
                audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
                if (usePrivilegedRootPath) {
                    // Privileged root path: inject via INCALL_MUSIC mixer without forcing speakerphone.
                    RootHelper.setInCallMusicUplink(true)
                } else {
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

                audioTrack = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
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
                if (usePrivilegedRootPath) {
                    val telephonyOut = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                        .firstOrNull { it.type == AudioDeviceInfo.TYPE_TELEPHONY }
                    if (telephonyOut != null) {
                        val routed = audioTrack.setPreferredDevice(telephonyOut)
                        Log.i(TAG, "setPreferredDevice(TYPE_TELEPHONY) -> $routed")
                    } else {
                        Log.w(TAG, "No TYPE_TELEPHONY output device reported")
                    }
                }
                activeRecord.startRecording()
                audioTrack.play()

                if (connectedSock != null) {
                    val modeTag = if (usePrivilegedRootPath) {
                        val hasTel = audioTrack.preferredDevice?.type == AudioDeviceInfo.TYPE_TELEPHONY
                        if (hasTel) "ROOT $chosenSourceName + TELEPHONY" else "ROOT $chosenSourceName — no speakerphone"
                    } else {
                        chosenSourceName
                    }
                    PhoneLinkClient.notifyExternalStatus("Call audio active via Wi-Fi ($modeTag)")
                    val outStream: OutputStream = connectedSock.getOutputStream()
                    val inStream: InputStream = connectedSock.getInputStream()

                    val playerThread = Thread {
                        val buf = ByteArray(640)
                        try {
                            while (running.get()) {
                                val read = inStream.read(buf)
                                if (read <= 0) break
                                audioTrack.write(buf, 0, read)
                            }
                        } catch (_: Exception) {
                        }
                    }
                    playerThread.start()

                    val recBuf = ByteArray(640)
                    while (running.get()) {
                        val read = activeRecord.read(recBuf, 0, recBuf.size)
                        if (read > 0) {
                            outStream.write(recBuf, 0, read)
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
                audioManager.mode = AudioManager.MODE_NORMAL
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
