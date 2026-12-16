package com.phonelink.mac

import android.annotation.SuppressLint
import android.content.Context
import android.os.Build
import android.telecom.TelecomManager
import android.telephony.SmsManager
import android.util.Log
import org.json.JSONObject
import java.io.BufferedReader
import java.io.BufferedWriter
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.InetSocketAddress
import java.net.Socket
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

object PhoneLinkClient {
    private const val TAG = "PhoneLinkClient"
    private const val PREFS = "phone_link_prefs"

    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val sendExecutor = Executors.newSingleThreadExecutor()
    private val running = AtomicBoolean(false)
    private val connected = AtomicBoolean(false)

    private var socket: Socket? = null
    private var writer: BufferedWriter? = null
    private var currentHost: String = ""

    var onStatusChanged: ((String) -> Unit)? = null
    var onDismissNotificationRequested: ((String) -> Unit)? = null

    fun isConnected(): Boolean = connected.get()

    fun connect(context: Context, host: String, port: Int, pin: String) {
        disconnect()
        currentHost = host
        running.set(true)
        val appContext = context.applicationContext
        val prefs = appContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val deviceId = prefs.getString("device_id", null) ?: UUID.randomUUID().toString().also {
            prefs.edit().putString("device_id", it).apply()
        }
        val savedToken = prefs.getString("session_token", null)

        ioExecutor.execute {
            while (running.get()) {
                try {
                    notifyStatus("Connecting to $host:$port...")
                    val sock = Socket()
                    sock.connect(InetSocketAddress(host, port), 5000)
                    sock.soTimeout = 30000
                    socket = sock
                    writer = BufferedWriter(OutputStreamWriter(sock.getOutputStream(), Charsets.UTF_8))
                    val reader = BufferedReader(InputStreamReader(sock.getInputStream(), Charsets.UTF_8))

                    val deviceName = "${Build.MANUFACTURER} ${Build.MODEL}".trim()
                    sendRaw(Protocol.pairRequest(deviceName, deviceId, pin, savedToken))

                    while (running.get()) {
                        val line = reader.readLine() ?: break
                        handleIncomingLine(appContext, line)
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "Connection error: ${e.message}")
                } finally {
                    connected.set(false)
                    CallAudioStreamer.stop()
                    closeSocket()
                    notifyStatus("Disconnected")
                }

                if (running.get()) {
                    try {
                        Thread.sleep(4000)
                    } catch (_: InterruptedException) {
                        break
                    }
                }
            }
        }
    }

    fun disconnect() {
        running.set(false)
        connected.set(false)
        CallAudioStreamer.stop()
        closeSocket()
        notifyStatus("Disconnected")
    }

    fun sendJsonLine(json: String) {
        if (!connected.get()) return
        sendExecutor.execute {
            sendRaw(json)
        }
    }

    private fun sendRaw(json: String) {
        try {
            writer?.apply {
                write(json)
                write("\n")
                flush()
            }
        } catch (e: Exception) {
            Log.w(TAG, "Send failed: ${e.message}")
        }
    }

    private fun handleIncomingLine(context: Context, line: String) {
        val obj = runCatching { JSONObject(line) }.getOrNull() ?: return
        val type = obj.optString("type")
        val payload = obj.optJSONObject("payload") ?: JSONObject()

        when (type) {
            "pair_ack" -> {
                val accepted = payload.optBoolean("accepted", false)
                val macName = payload.optString("mac_name", "Mac")
                if (accepted) {
                    val token = payload.optString("session_token", "")
                    if (token.isNotEmpty()) {
                        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                            .edit().putString("session_token", token).apply()
                    }
                    connected.set(true)
                    notifyStatus("Connected to $macName")
                    // Push initial SMS inbox on connect
                    sendExecutor.execute {
                        val history = SmsRepository.readRecentSms(context, 200)
                        if (history.isNotEmpty()) {
                            sendRaw(Protocol.smsHistory(history))
                        }
                    }
                } else {
                    connected.set(false)
                    running.set(false)
                    notifyStatus("Pairing rejected (check PIN)")
                }
            }
            "request_sms_history" -> {
                val limit = payload.optInt("limit", 200)
                sendExecutor.execute {
                    val history = SmsRepository.readRecentSms(context, limit)
                    sendRaw(Protocol.smsHistory(history))
                }
            }
            "call_action" -> {
                val action = payload.optString("action")
                handleCallAction(context, action)
            }
            "audio_control" -> {
                val enabled = payload.optBoolean("enabled", false)
                if (enabled && currentHost.isNotEmpty()) {
                    CallAudioStreamer.start(context, currentHost)
                } else {
                    CallAudioStreamer.stop()
                }
            }
            "dismiss_notification" -> {
                val id = payload.optString("id")
                if (id.isNotEmpty()) {
                    onDismissNotificationRequested?.invoke(id)
                }
            }
            "send_sms" -> {
                val number = payload.optString("phone_number")
                val message = payload.optString("message")
                if (number.isNotEmpty() && message.isNotEmpty()) {
                    sendSms(context, number, message)
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun handleCallAction(context: Context, action: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return
        val telecom = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager ?: return
        try {
            when (action) {
                "answer" -> {
                    @Suppress("DEPRECATION")
                    telecom.acceptRingingCall()
                }
                "reject", "end" -> {
                    @Suppress("DEPRECATION")
                    telecom.endCall()
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Call action '$action' failed: ${e.message}")
        }
    }

    private fun sendSms(context: Context, phoneNumber: String, message: String) {
        try {
            val smsManager = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                context.getSystemService(SmsManager::class.java)
            } else {
                @Suppress("DEPRECATION")
                SmsManager.getDefault()
            }
            val parts = smsManager.divideMessage(message)
            smsManager.sendMultipartTextMessage(phoneNumber, null, parts, null, null)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to send SMS: ${e.message}")
        }
    }

    private fun closeSocket() {
        runCatching { writer?.close() }
        runCatching { socket?.close() }
        writer = null
        socket = null
    }

    private fun notifyStatus(status: String) {
        onStatusChanged?.invoke(status)
    }
}
