package com.phonelink.mac

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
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
        const val CHANNEL_ID = "phone_link_mirror"
        const val EXTRA_RESULT_CODE = "result_code"
        const val EXTRA_DATA = "data"
        const val EXTRA_HOST = "host"
        private const val MIRROR_PORT = 48724

        @Volatile
        var activeInstance: ScreenMirrorService? = null
    }

    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var handlerThread: HandlerThread? = null
    private var socket: Socket? = null
    private var outStream: DataOutputStream? = null
    private val running = AtomicBoolean(false)
    private var lastFrameTimeMs = 0L

    override fun onCreate() {
        super.onCreate()
        activeInstance = this
        createChannel()
        val notif: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Phone Link Screen Mirror")
            .setContentText("Casting screen to Mac")
            .setSmallIcon(R.mipmap.ic_launcher)
            .setOngoing(true)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ServiceCompat.startForeground(this, 1002, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(1002, notif)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val resultCode = intent?.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED) ?: Activity.RESULT_CANCELED
        @Suppress("DEPRECATION")
        val data: Intent? = intent?.getParcelableExtra(EXTRA_DATA)
        val host = intent?.getStringExtra(EXTRA_HOST).orEmpty()

        if (resultCode != Activity.RESULT_OK || data == null || host.isEmpty()) {
            stopSelf()
            return START_NOT_STICKY
        }

        startMirroring(resultCode, data, host)
        return START_NOT_STICKY
    }

    private fun startMirroring(resultCode: Int, data: Intent, host: String) {
        running.set(true)
        val dm = resources.displayMetrics
        val targetW = 480
        val targetH = ((dm.heightPixels.toFloat() / dm.widthPixels.coerceAtLeast(1)) * targetW).toInt().coerceAtLeast(640)
        val density = dm.densityDpi

        val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        val projection = mgr.getMediaProjection(resultCode, data)
        mediaProjection = projection

        val thread = HandlerThread("ScreenMirrorThread").apply { start() }
        handlerThread = thread
        val bgHandler = Handler(thread.looper)

        // Required on Android 14+ (API 34+) BEFORE createVirtualDisplay()
        projection.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                PhoneLinkClient.onStatusChanged?.invoke("Screen share stopped")
                stopSelf()
            }
        }, bgHandler)

        Thread {
            try {
                val sock = Socket()
                sock.tcpNoDelay = true
                sock.connect(InetSocketAddress(host, MIRROR_PORT), 5000)
                socket = sock
                outStream = DataOutputStream(BufferedOutputStream(sock.getOutputStream(), 65536))

                val reader = ImageReader.newInstance(targetW, targetH, PixelFormat.RGBA_8888, 2)
                imageReader = reader

                reader.setOnImageAvailableListener({ ir ->
                    val image = runCatching { ir.acquireLatestImage() }.getOrNull() ?: return@setOnImageAvailableListener
                    try {
                        val now = System.currentTimeMillis()
                        if (!running.get() || now - lastFrameTimeMs < 45) return@setOnImageAvailableListener
                        lastFrameTimeMs = now

                        val plane = image.planes[0]
                        val buffer = plane.buffer
                        val pixelStride = plane.pixelStride
                        val rowStride = plane.rowStride
                        val rowPadding = rowStride - pixelStride * targetW

                        val bmp = Bitmap.createBitmap(targetW + rowPadding / pixelStride, targetH, Bitmap.Config.ARGB_8888)
                        bmp.copyPixelsFromBuffer(buffer)
                        val cropped = if (rowPadding > 0) Bitmap.createBitmap(bmp, 0, 0, targetW, targetH) else bmp

                        val baos = ByteArrayOutputStream()
                        cropped.compress(Bitmap.CompressFormat.JPEG, 65, baos)
                        if (cropped !== bmp) cropped.recycle()
                        bmp.recycle()

                        val bytes = baos.toByteArray()
                        outStream?.apply {
                            writeInt(bytes.size)
                            write(bytes)
                            flush()
                        }
                    } catch (e: Exception) {
                        PhoneLinkClient.onStatusChanged?.invoke("Screen mirror ended: ${e.message}")
                        stopSelf()
                    } finally {
                        image.close()
                    }
                }, bgHandler)

                virtualDisplay = projection.createVirtualDisplay(
                    "PhoneLinkMirror",
                    targetW,
                    targetH,
                    density,
                    DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                    reader.surface,
                    null,
                    bgHandler
                )
                PhoneLinkClient.onStatusChanged?.invoke("Screen mirroring active -> $host")
            } catch (e: Exception) {
                PhoneLinkClient.onStatusChanged?.invoke("Screen mirror failed: ${e.message}")
                stopSelf()
            }
        }.start()
    }

    override fun onDestroy() {
        running.set(false)
        if (activeInstance === this) activeInstance = null
        runCatching { virtualDisplay?.release() }
        runCatching { imageReader?.close() }
        runCatching { mediaProjection?.stop() }
        runCatching { handlerThread?.quitSafely() }
        runCatching { outStream?.close() }
        runCatching { socket?.close() }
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
