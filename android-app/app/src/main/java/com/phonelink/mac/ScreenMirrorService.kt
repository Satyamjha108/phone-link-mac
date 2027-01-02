package com.phonelink.mac

import android.annotation.SuppressLint
import android.app.Activity
import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.util.Base64
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import java.io.BufferedOutputStream
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.atomic.AtomicBoolean

class ScreenMirrorService : Service() {

    companion object {
        private const val TAG = "ScreenMirrorService"
        private const val NOTIFICATION_ID = 1002
        const val CHANNEL_ID = "phone_link_mirror"
        const val EXTRA_RESULT_CODE = "result_code"
        const val EXTRA_DATA = "data"
        const val EXTRA_HOST = "host"
        const val EXTRA_AUDIO_ONLY = "audio_only"
        private const val MIRROR_PORT = 48724
        private const val AUDIO_PORT = 48722

        @Volatile
        var activeInstance: ScreenMirrorService? = null
    }

    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var handlerThread: HandlerThread? = null
    private var bgHandler: Handler? = null
    private var socket: Socket? = null
    private var outStream: DataOutputStream? = null
    private var mirrorChannel: SecureChannelV2? = null
    private var audioSocket: Socket? = null
    private var audioRecord: AudioRecord? = null
    private var didMuteMusic = false
    private val running = AtomicBoolean(false)
    private val isForeground = AtomicBoolean(false)
    private val sessionGen = java.util.concurrent.atomic.AtomicInteger(0)
    private var lastFrameTimeMs = 0L

    @Volatile private var currentTargetW = 480
    @Volatile private var currentTargetH = 854
    @Volatile private var useBluetoothMirror = false
    @Volatile private var lowLatency5gMode = false
    @Volatile private var adaptiveIntervalMs = 45L
    @Volatile private var adaptiveQuality = 65
    private var currentDensity = 320

    override fun onCreate() {
        super.onCreate()
        activeInstance = this
        createChannel()
        promoteToForeground("Preparing screen mirroring…")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) {
            Log.w(TAG, "Null intent on restart; stopping service.")
            stopForegroundAndSelf(startId)
            return START_NOT_STICKY
        }

        val resultCode = intent.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED)
        val data: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(EXTRA_DATA, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(EXTRA_DATA)
        }
        val host = intent.getStringExtra(EXTRA_HOST).orEmpty()
        val audioOnly = intent.getBooleanExtra(EXTRA_AUDIO_ONLY, false)

        if (resultCode != Activity.RESULT_OK || data == null || (host.isEmpty() && !PhoneLinkClient.isConnected())) {
            Log.w(TAG, "Invalid mirror intent extras (resultCode=$resultCode, hasData=${data != null})")
            promoteToForeground("Stopping screen mirroring…")
            stopForegroundAndSelf(startId)
            return START_NOT_STICKY
        }

        val prefs = getSharedPreferences("phone_link_prefs", Context.MODE_PRIVATE)
        lowLatency5gMode = prefs.getBoolean("low_latency_mirror", false)
        adaptiveIntervalMs = if (lowLatency5gMode) 28L else 45L
        adaptiveQuality = if (lowLatency5gMode) 52 else 65
        if (!startMirroring(resultCode, data, host, audioOnly)) {
            stopForegroundAndSelf(startId)
        }
        return START_NOT_STICKY
    }

    private fun promoteToForeground(statusText: String): Boolean {
        // onCreate() already establishes the mediaProjection FGS type before capture.
        // Reissuing startForeground() here can make Android 17 observe a type-less
        // foreground-service transition and stop the active MediaProjection.
        if (isForeground.get()) return true

        val notif: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Phone Link Screen & Audio")
            .setContentText(statusText)
            .setSmallIcon(R.drawable.ic_stat_phone_link)
            .setOngoing(true)
            .setSilent(true)
            .build()

        val fgsType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
        } else {
            0
        }

        return try {
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notif, fgsType)
            isForeground.set(true)
            true
        } catch (e: SecurityException) {
            Log.e(TAG, "SecurityException calling startForeground(MEDIA_PROJECTION)", e)
            false
        } catch (e: Exception) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                e is ForegroundServiceStartNotAllowedException
            ) {
                Log.e(TAG, "FGS start not allowed for ScreenMirrorService", e)
            } else {
                Log.e(TAG, "Unexpected error calling startForeground()", e)
            }
            false
        }
    }

    private fun stopForegroundAndSelf(startId: Int? = null) {
        releaseCaptureResources()
        isForeground.set(false)
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        if (startId != null) stopSelf(startId) else stopSelf()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (!running.get()) return
        val (newW, newH) = computeTargetDimensions()
        if (newW != currentTargetW || newH != currentTargetH) {
            resizeCapture(newW, newH)
        }
    }

    private fun computeTargetDimensions(): Pair<Int, Int> {
        val dm = resources.displayMetrics
        val w = dm.widthPixels.coerceAtLeast(1)
        val h = dm.heightPixels.coerceAtLeast(1)
        currentDensity = dm.densityDpi
        return if (w > h) {
            // Landscape
            val targetH = 480
            val targetW = ((w.toFloat() / h) * targetH).toInt().coerceAtLeast(640)
            Pair(targetW, targetH)
        } else {
            // Portrait
            val targetW = 480
            val targetH = ((h.toFloat() / w) * targetW).toInt().coerceAtLeast(640)
            Pair(targetW, targetH)
        }
    }

    private fun createReader(w: Int, h: Int): ImageReader {
        val reader = ImageReader.newInstance(w, h, PixelFormat.RGBA_8888, 2)
        reader.setOnImageAvailableListener({ ir ->
            val image = runCatching { ir.acquireLatestImage() }.getOrNull() ?: return@setOnImageAvailableListener
            try {
                val now = System.currentTimeMillis()
                val minInterval = if (useBluetoothMirror) 140L else adaptiveIntervalMs
                if (!running.get() || now - lastFrameTimeMs < minInterval) return@setOnImageAvailableListener
                lastFrameTimeMs = now

                val curW = currentTargetW
                val curH = currentTargetH
                if (image.width != curW || image.height != curH) return@setOnImageAvailableListener

                val plane = image.planes[0]
                val buffer = plane.buffer
                val pixelStride = plane.pixelStride
                val rowStride = plane.rowStride
                val rowPadding = rowStride - pixelStride * curW

                val bmp = Bitmap.createBitmap(curW + rowPadding / pixelStride, curH, Bitmap.Config.ARGB_8888)
                bmp.copyPixelsFromBuffer(buffer)
                val cropped = if (rowPadding > 0) Bitmap.createBitmap(bmp, 0, 0, curW, curH) else bmp

                val baos = ByteArrayOutputStream()
                val quality = if (useBluetoothMirror) 42 else adaptiveQuality
                cropped.compress(Bitmap.CompressFormat.JPEG, quality, baos)
                if (cropped !== bmp) cropped.recycle()
                bmp.recycle()

                val bytes = baos.toByteArray()
                if (useBluetoothMirror) {
                    val b64 = Base64.encodeToString(bytes, Base64.NO_WRAP)
                    PhoneLinkClient.sendJsonLine(Protocol.btScreenFrame(b64))
                } else {
                    val sendStart = System.currentTimeMillis()
                    outStream?.apply {
                        val ch = mirrorChannel
                        if (ch != null) {
                            write(ch.sealFrame(bytes))
                        } else {
                            writeInt(bytes.size)
                            write(bytes)
                        }
                        flush()
                    }
                    // Congestion-aware pacing for 5G / WireGuard gaming: back off before frames queue up.
                    if (lowLatency5gMode) {
                        val sendDurationMs = System.currentTimeMillis() - sendStart
                        if (sendDurationMs > 22L) {
                            adaptiveIntervalMs = (adaptiveIntervalMs + 12L).coerceAtMost(110L)
                            adaptiveQuality = (adaptiveQuality - 4).coerceAtLeast(38)
                        } else if (sendDurationMs < 10L) {
                            adaptiveIntervalMs = (adaptiveIntervalMs - 4L).coerceAtLeast(28L)
                            adaptiveQuality = (adaptiveQuality + 2).coerceAtMost(54)
                        }
                    }
                }
            } catch (e: Exception) {
                PhoneLinkClient.onStatusChanged?.invoke("Screen mirror ended: ${e.message}")
                stopSelf()
            } finally {
                image.close()
            }
        }, bgHandler)
        return reader
    }

    private fun resizeCapture(newW: Int, newH: Int) {
        bgHandler?.post {
            runCatching {
                val oldReader = imageReader
                currentTargetW = newW
                currentTargetH = newH
                val newReader = createReader(newW, newH)
                imageReader = newReader
                virtualDisplay?.resize(newW, newH, currentDensity)
                virtualDisplay?.surface = newReader.surface
                oldReader?.close()
            }
        }
    }

    private fun releaseCaptureResources() {
        runCatching { audioRecord?.stop(); audioRecord?.release() }
        audioRecord = null
        runCatching { audioSocket?.close() }
        audioSocket = null
        runCatching { virtualDisplay?.release() }
        virtualDisplay = null
        runCatching { imageReader?.close() }
        imageReader = null
        runCatching { mediaProjection?.stop() }
        mediaProjection = null
        runCatching { handlerThread?.quitSafely() }
        handlerThread = null
        runCatching { outStream?.close() }
        outStream = null
        runCatching { socket?.close() }
        socket = null
    }

    private fun startMirroring(resultCode: Int, data: Intent, host: String, audioOnly: Boolean): Boolean {
        // Increment session generation BEFORE stopping old resources so any stale
        // MediaProjection.Callback.onStop() from the previous session is ignored.
        val myGen = sessionGen.incrementAndGet()

        // 1. Release any prior capture session FIRST so it cannot tear down
        //    the newly-promoted FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION state.
        releaseCaptureResources()

        // 2. Actively promote with MEDIA_PROJECTION immediately before getMediaProjection().
        if (!promoteToForeground("Casting screen & media audio to Mac")) {
            Log.e(TAG, "Failed to enter MEDIA_PROJECTION foreground state; aborting capture.")
            PhoneLinkClient.onStatusChanged?.invoke("Screen share permission required: tap Share Screen again")
            return false
        }

        running.set(true)
        val (initW, initH) = computeTargetDimensions()
        currentTargetW = initW
        currentTargetH = initH

        val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        val projection = try {
            mgr.getMediaProjection(resultCode, data)
        } catch (e: SecurityException) {
            Log.e(TAG, "SecurityException acquiring MediaProjection", e)
            PhoneLinkClient.onStatusChanged?.invoke("Screen permission expired: tap Share Screen again")
            return false
        } catch (e: IllegalStateException) {
            Log.e(TAG, "IllegalStateException acquiring MediaProjection", e)
            PhoneLinkClient.onStatusChanged?.invoke("Screen permission expired: tap Share Screen again")
            return false
        } ?: run {
            Log.e(TAG, "getMediaProjection() returned null")
            PhoneLinkClient.onStatusChanged?.invoke("Screen share failed: projection unavailable")
            return false
        }
        mediaProjection = projection

        val thread = HandlerThread("ScreenMirrorThread").apply { start() }
        handlerThread = thread
        bgHandler = Handler(thread.looper)

        projection.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                if (sessionGen.get() == myGen) {
                    PhoneLinkClient.onStatusChanged?.invoke("Stream stopped")
                    stopSelf()
                }
            }
        }, bgHandler)

        if (audioOnly) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startInternalAudioStream(projection, host)
            }
            return true
        }

        val targetHost = PhoneLinkClient.currentHost.ifEmpty { host }
        val reader = createReader(initW, initH)
        imageReader = reader

        // Create the VirtualDisplay IMMEDIATELY after registerCallback so Android 14–17
        // never stops an idle MediaProjection token while TCP connects over 5G/WireGuard.
        try {
            virtualDisplay = projection.createVirtualDisplay(
                "PhoneLinkMirror",
                initW,
                initH,
                currentDensity,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                reader.surface,
                null,
                bgHandler
            )
        } catch (se: SecurityException) {
            Log.e(TAG, "SecurityException creating VirtualDisplay", se)
            PhoneLinkClient.onStatusChanged?.invoke("Screen permission expired: tap Share Screen again")
            return false
        } catch (e: Exception) {
            Log.e(TAG, "Error creating VirtualDisplay", e)
            PhoneLinkClient.onStatusChanged?.invoke("Screen mirror failed: ${e.message}")
            return false
        }

        Thread {
            try {
                val connectedTcp = if (targetHost.isNotEmpty()) {
                    runCatching {
                        val sock = Socket()
                        sock.tcpNoDelay = true
                        if (lowLatency5gMode) {
                            sock.sendBufferSize = 32768
                        }
                        sock.connect(InetSocketAddress(targetHost, MIRROR_PORT), 4500)
                        socket = sock
                        val bufBytes = if (lowLatency5gMode) 32768 else 65536
                        outStream = DataOutputStream(BufferedOutputStream(sock.getOutputStream(), bufBytes))
                        mirrorChannel = PhoneLinkClient.sessionKeys?.mirror?.let { SecureChannelV2(it, isServer = false) }
                        true
                    }.onFailure { err ->
                        Log.w(TAG, "Mirror TCP $targetHost:$MIRROR_PORT failed: ${err.message}")
                    }.getOrDefault(false)
                } else {
                    false
                }

                if (!running.get() || sessionGen.get() != myGen) return@Thread

                if (!connectedTcp) {
                    if (!PhoneLinkClient.isConnected()) {
                        PhoneLinkClient.onStatusChanged?.invoke("Screen mirror failed: Mac unreachable")
                        stopSelf()
                        return@Thread
                    }
                    useBluetoothMirror = true
                } else {
                    useBluetoothMirror = false
                }

                PhoneLinkClient.onStatusChanged?.invoke(
                    if (useBluetoothMirror) "Screen mirroring via Bluetooth" else "Screen & audio -> $targetHost"
                )

                if (!useBluetoothMirror && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    startInternalAudioStream(projection, targetHost)
                }
            } catch (se: SecurityException) {
                PhoneLinkClient.onStatusChanged?.invoke("Screen permission expired: tap Share Screen again")
                stopSelf()
            } catch (e: Exception) {
                PhoneLinkClient.onStatusChanged?.invoke("Screen mirror failed: ${e.message}")
                stopSelf()
            }
        }.start()
        return true
    }

    @SuppressLint("MissingPermission")
    private fun startInternalAudioStream(projection: MediaProjection, host: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        Thread {
            try {
                var sock: Socket? = null
                for (attempt in 1..15) {
                    if (!running.get()) break
                    try {
                        val s = Socket()
                        s.tcpNoDelay = true
                        s.connect(InetSocketAddress(host, AUDIO_PORT), 2000)
                        sock = s
                        break
                    } catch (_: Exception) {
                        Thread.sleep(400)
                    }
                }
                val connectedSock = sock ?: run {
                    PhoneLinkClient.onStatusChanged?.invoke("Audio bridge unreachable on :$AUDIO_PORT")
                    return@Thread
                }
                audioSocket = connectedSock

                // Mute phone media speaker AFTER audio stream connects (ADJUST_MUTE keeps AudioPlaybackCapture active)
                val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_MUTE, 0)
                didMuteMusic = true

                val config = AudioPlaybackCaptureConfiguration.Builder(projection)
                    .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                    .addMatchingUsage(AudioAttributes.USAGE_GAME)
                    .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                    .build()

                val sampleRate = 16_000
                val bufSize = AudioRecord.getMinBufferSize(
                    sampleRate,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT
                ).coerceAtLeast(1280)

                val rec = AudioRecord.Builder()
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(sampleRate)
                            .setChannelMask(AudioFormat.CHANNEL_IN_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(bufSize)
                    .setAudioPlaybackCaptureConfig(config)
                    .build()

                audioRecord = rec
                rec.startRecording()
                PhoneLinkClient.onStatusChanged?.invoke("Screen + Media Audio -> Mac active")

                val out = connectedSock.getOutputStream()
                val audioCh = PhoneLinkClient.sessionKeys?.audio?.let { SecureChannelV2(it, isServer = false) }
                val buf = ByteArray(640)
                while (running.get()) {
                    val read = rec.read(buf, 0, buf.size)
                    if (read > 0) {
                        if (audioCh != null) {
                            out.write(audioCh.sealFrame(buf.copyOf(read)))
                        } else {
                            out.write(buf, 0, read)
                        }
                        out.flush()
                    }
                }
            } catch (e: Exception) {
                PhoneLinkClient.onStatusChanged?.invoke("Audio capture error: ${e.message}")
            }
        }.start()
    }

    override fun onDestroy() {
        running.set(false)
        isForeground.set(false)
        if (activeInstance === this) activeInstance = null
        if (didMuteMusic) {
            runCatching {
                val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_UNMUTE, 0)
            }
            didMuteMusic = false
        }
        releaseCaptureResources()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(CHANNEL_ID, "Screen Mirror", NotificationManager.IMPORTANCE_LOW)
            getSystemService(NotificationManager::class.java).createNotificationChannel(ch)
        }
    }
}
