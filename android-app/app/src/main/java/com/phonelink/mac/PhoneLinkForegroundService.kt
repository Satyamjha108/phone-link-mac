package com.phonelink.mac

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.database.Cursor
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.ContactsContract
import android.provider.Telephony
import android.telephony.TelephonyManager
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import java.util.UUID

class PhoneLinkForegroundService : Service() {

    companion object {
        const val CHANNEL_ID = "phone_link_sync"
        const val EXTRA_HOST = "host"
        const val EXTRA_PORT = "port"
        const val EXTRA_PIN = "pin"
    }

    private val handler = Handler(Looper.getMainLooper())
    private var lastCallState = TelephonyManager.EXTRA_STATE_IDLE
    private var activeCallId: String? = null
    private var lastIncomingNumber: String = ""

    private val statusRunnable = object : Runnable {
        override fun run() {
            if (PhoneLinkClient.isConnected()) {
                sendBatteryStatus()
                PhoneLinkClient.sendJsonLine(Protocol.ping())
            }
            handler.postDelayed(this, 20_000)
        }
    }

    private val phoneStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action != TelephonyManager.ACTION_PHONE_STATE_CHANGED) return
            val state = intent.getStringExtra(TelephonyManager.EXTRA_STATE) ?: return
            @Suppress("DEPRECATION")
            val number = intent.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER)
            if (!number.isNullOrEmpty()) {
                lastIncomingNumber = number
            }

            when (state) {
                TelephonyManager.EXTRA_STATE_RINGING -> {
                    activeCallId = UUID.randomUUID().toString()
                    val contact = resolveContactName(lastIncomingNumber)
                    PhoneLinkClient.sendJsonLine(
                        Protocol.callEvent(activeCallId!!, "ringing", lastIncomingNumber, contact)
                    )
                }
                TelephonyManager.EXTRA_STATE_OFFHOOK -> {
                    val id = activeCallId ?: UUID.randomUUID().toString().also { activeCallId = it }
                    val contact = resolveContactName(lastIncomingNumber)
                    PhoneLinkClient.sendJsonLine(
                        Protocol.callEvent(id, "offhook", lastIncomingNumber, contact)
                    )
                }
                TelephonyManager.EXTRA_STATE_IDLE -> {
                    val id = activeCallId ?: return
                    val eventState = if (lastCallState == TelephonyManager.EXTRA_STATE_RINGING) "missed" else "idle"
                    val contact = resolveContactName(lastIncomingNumber)
                    PhoneLinkClient.sendJsonLine(
                        Protocol.callEvent(id, eventState, lastIncomingNumber, contact)
                    )
                    activeCallId = null
                    lastIncomingNumber = ""
                }
            }
            lastCallState = state
        }
    }

    private val smsReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
            val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent)
            if (messages.isNullOrEmpty()) return
            val sender = messages[0].originatingAddress.orEmpty()
            val body = messages.joinToString("") { it.messageBody.orEmpty() }
            if (sender.isEmpty() || body.isEmpty()) return
            val contact = resolveContactName(sender)
            val record = SmsRecord(
                id = UUID.randomUUID().toString(),
                threadId = sender,
                phoneNumber = sender,
                contactName = contact,
                body = body,
                dateMs = System.currentTimeMillis(),
                isOutgoing = false
            )
            PhoneLinkClient.sendJsonLine(Protocol.smsReceived(record))
            OtpExtractor.extract(body)?.let { otp ->
                PhoneLinkClient.sendJsonLine(Protocol.otpDetected(otp, contact ?: sender, body))
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        val notification = buildNotification("Phone Link is running")
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceCompat.startForeground(
                    this,
                    1001,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                )
            } else {
                startForeground(1001, notification)
            }
        }
        runCatching {
            ContextCompat.registerReceiver(
                this,
                phoneStateReceiver,
                IntentFilter(TelephonyManager.ACTION_PHONE_STATE_CHANGED),
                ContextCompat.RECEIVER_EXPORTED
            )
        }
        runCatching {
            ContextCompat.registerReceiver(
                this,
                smsReceiver,
                IntentFilter(Telephony.Sms.Intents.SMS_RECEIVED_ACTION),
                ContextCompat.RECEIVER_EXPORTED
            )
        }
        handler.post(statusRunnable)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val prefs = getSharedPreferences("phone_link_prefs", Context.MODE_PRIVATE)
        val savedHost = prefs.getString("last_host", "").orEmpty()
        val savedPort = prefs.getInt("last_port", 48721)
        val hasToken = !prefs.getString("session_token", null).isNullOrEmpty()

        val incomingHost = intent?.getStringExtra(EXTRA_HOST)
        val host = when {
            !incomingHost.isNullOrEmpty() -> incomingHost
            savedHost.isNotEmpty() -> savedHost
            hasToken -> "" // Allow Bonjour MacDiscovery to find live IP automatically
            else -> return START_NOT_STICKY
        }
        val port = intent?.getIntExtra(EXTRA_PORT, savedPort) ?: savedPort
        val pin = intent?.getStringExtra(EXTRA_PIN) ?: ""

        if (host.isNotEmpty()) {
            prefs.edit().putString("last_host", host).putInt("last_port", port).apply()
        }
        PhoneLinkClient.connect(this, host, port, pin)
        return START_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacks(statusRunnable)
        runCatching { unregisterReceiver(phoneStateReceiver) }
        runCatching { unregisterReceiver(smsReceiver) }
        PhoneLinkClient.disconnect()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun sendBatteryStatus() {
        runCatching {
            val bm = getSystemService(Context.BATTERY_SERVICE) as? BatteryManager ?: return
            val level = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
            val isCharging = bm.isCharging
            val deviceName = "${Build.MANUFACTURER} ${Build.MODEL}".trim()
            PhoneLinkClient.sendJsonLine(Protocol.deviceStatus(deviceName, level, isCharging))
        }
    }

    private fun resolveContactName(phoneNumber: String): String? {
        if (phoneNumber.isEmpty()) return null
        return try {
            val uri = Uri.withAppendedPath(ContactsContract.PhoneLookup.CONTENT_FILTER_URI, Uri.encode(phoneNumber))
            val cursor: Cursor? = contentResolver.query(
                uri,
                arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME),
                null,
                null,
                null
            )
            cursor?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        } catch (_: SecurityException) {
            null
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Phone Link Sync",
                NotificationManager.IMPORTANCE_LOW
            )
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    private fun buildNotification(text: String): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Phone Link for Mac")
            .setContentText(text)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setOngoing(true)
            .build()
    }
}
