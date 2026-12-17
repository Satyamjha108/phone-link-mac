package com.phonelink.mac

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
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

    @SuppressLint("MissingPermission")
    fun start(context: Context, host: String) {
        if (running.getAndSet(true)) return
        val appContext = context.applicationContext

        Thread {
            var audioRecord: AudioRecord? = null
            var audioTrack: AudioTrack? = null
            val audioManager = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager

            try {
                audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
                @Suppress("DEPRECATION")
                if (!audioManager.isBluetoothScoOn && !audioManager.isBluetoothA2dpOn) {
                    audioManager.isSpeakerphoneOn = true
                }

                // Retry briefly in case Mac's audio listener is still binding port 48722
                var sock: Socket? = null
                for (attempt in 1..5) {
                    if (!running.get()) break
                    try {
                        val s = Socket()
                        s.connect(InetSocketAddress(host, AUDIO_PORT), 2000)
                        sock = s
                        break
                    } catch (_: Exception) {
                        Thread.sleep(250)
                    }
                }
                val connectedSock = sock ?: throw IllegalStateException("Could not connect to Mac audio port")
                socket = connectedSock

                val recBufSize = AudioRecord.getMinBufferSize(
                    SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT
                ).coerceAtLeast(1280)

                // Try VOICE_CALL (works on rooted/privileged devices), fall back to VOICE_COMMUNICATION
                audioRecord = runCatching {
                    val r = AudioRecord(
                        MediaRecorder.AudioSource.VOICE_CALL,
                        SAMPLE_RATE,
                        AudioFormat.CHANNEL_IN_MONO,
                        AudioFormat.ENCODING_PCM_16BIT,
                        recBufSize
                    )
                    if (r.state == AudioRecord.STATE_INITIALIZED) r else {
                        r.release()
                        null
                    }
                }.getOrNull() ?: AudioRecord(
                    MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                    SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                    recBufSize
                )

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

                audioRecord.startRecording()
                audioTrack.play()

                val outStream: OutputStream = connectedSock.getOutputStream()
                val inStream: InputStream = connectedSock.getInputStream()

                // Reader thread: Mac Mic -> Phone Speaker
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

                // Writer loop: Phone Mic -> Mac Speaker
                val recBuf = ByteArray(640)
                while (running.get()) {
                    val read = audioRecord.read(recBuf, 0, recBuf.size)
                    if (read > 0) {
                        outStream.write(recBuf, 0, read)
                        outStream.flush()
                    }
                }
            } catch (e: Exception) {
                Log.w(TAG, "Audio stream ended: ${e.message}")
            } finally {
                running.set(false)
                runCatching { audioRecord?.stop(); audioRecord?.release() }
                runCatching { audioTrack?.stop(); audioTrack?.release() }
                runCatching { socket?.close() }
                socket = null
                audioManager.mode = AudioManager.MODE_NORMAL
            }
        }.start()
    }

    fun stop() {
        running.set(false)
        runCatching { socket?.close() }
        socket = null
    }
}
