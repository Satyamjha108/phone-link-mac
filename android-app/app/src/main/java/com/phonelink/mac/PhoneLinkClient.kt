package com.phonelink.mac

import android.annotation.SuppressLint
import android.app.NotificationManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.telecom.TelecomManager
import android.telephony.SmsManager
import android.util.Base64
import android.util.Log
import android.view.KeyEvent
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.BufferedWriter
import java.io.ByteArrayOutputStream
import java.io.OutputStream
import java.io.OutputStreamWriter
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.Socket
import java.security.KeyPair
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

object PhoneLinkClient {
    private const val TAG = "PhoneLinkClient"
    private const val PREFS = "phone_link_prefs"

    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val sendExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val running = AtomicBoolean(false)
    private val connected = AtomicBoolean(false)

    private var socket: Socket? = null
    private var writer: BufferedWriter? = null
    private var tcpOut: OutputStream? = null
    @Volatile private var controlChannel: SecureChannelV2? = null
    @Volatile var sessionKeys: SecureChannelV2.SessionKeys? = null
        private set
    private var pendingKeyPair: KeyPair? = null
    private var pendingPin: String = ""
    var currentHost: String = ""
        private set

    private var activePlayer: MediaPlayer? = null
    private var activeVibrator: Vibrator? = null
    private var savedAlarmVolume: Int? = null
    private val btFileBuffers = mutableMapOf<String, MutableMap<Int, ByteArray>>()
    @Volatile var isRinging: Boolean = false
        private set

    var onStatusChanged: ((String) -> Unit)? = null
    var onRingStateChanged: ((Boolean) -> Unit)? = null
    var onCameraSnapRequested: (() -> Unit)? = null
    var onScreenMirrorRequested: (() -> Unit)? = null
    var onDismissNotificationRequested: ((String) -> Unit)? = null

    fun isConnected(): Boolean = connected.get()

    fun isWireGuardHost(host: String?): Boolean = host?.trim()?.startsWith("10.77.77.") == true

    /** True when a VPN / WireGuard / tunnel interface is active on the phone. */
    fun isTunnelActive(context: Context): Boolean {
        runCatching {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            if (cm != null) {
                for (network in cm.allNetworks) {
                    val caps = cm.getNetworkCapabilities(network) ?: continue
                    if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) return true
                }
            }
        }
        return runCatching {
            NetworkInterface.getNetworkInterfaces()?.toList()?.any { ni ->
                ni.isUp && (ni.name.startsWith("tun") || ni.name.startsWith("wg") ||
                    ni.name.startsWith("utun") || ni.name.startsWith("ppp"))
            } == true
        }.getOrDefault(false)
    }

    fun isWireGuardOrTunnelActive(context: Context, vararg hosts: String?): Boolean =
        hosts.any { isWireGuardHost(it) } || isWireGuardHost(currentHost) || isTunnelActive(context)

    fun notifyExternalStatus(msg: String) = notifyStatus(msg)

    fun connect(context: Context, host: String, port: Int, pin: String, remoteHost: String = "") {
        disconnect()
        currentHost = host.ifEmpty { remoteHost }
        running.set(true)
        val appContext = context.applicationContext
        FileTransferClient.startReceiver(appContext)
        MacDiscovery.start(appContext) { discoveredHost, _ ->
            if (!connected.get() && currentHost != discoveredHost) {
                currentHost = discoveredHost
            }
        }
        val prefs = appContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val effectiveRemoteHost = remoteHost.ifEmpty { prefs.getString("remote_host", "").orEmpty() }
        val deviceId = prefs.getString("device_id", null) ?: UUID.randomUUID().toString().also {
            prefs.edit().putString("device_id", it).apply()
        }
        val savedToken = prefs.getString("session_token", null)

        ioExecutor.execute {
            while (running.get()) {
                var connectedAny = false
                val discoveredHost = MacDiscovery.lastHost?.takeIf { it.isNotEmpty() }
                val targetPort = MacDiscovery.lastPort?.takeIf { it > 0 } ?: port

                // Ordered candidates: live Bonjour LAN IP -> saved Wi-Fi IP -> 5G / WireGuard Peer IP
                // When WireGuard/VPN is active, prefer the 10.77.77.x tunnel peer first.
                val tunnelActive = isWireGuardOrTunnelActive(appContext, host, effectiveRemoteHost)
                val candidates = linkedSetOf<Pair<String, Boolean>>()
                if (tunnelActive && effectiveRemoteHost.isNotEmpty()) {
                    candidates.add(effectiveRemoteHost to true)
                }
                discoveredHost?.let { candidates.add(it to false) }
                if (host.isNotEmpty()) candidates.add(host to false)
                if (effectiveRemoteHost.isNotEmpty()) candidates.add(effectiveRemoteHost to true)

                // 1. Try Wi-Fi LAN first, then seamless 5G / WireGuard peer IP fallback
                for ((candidateHost, isRemote5g) in candidates) {
                    if (!running.get() || connectedAny) break
                    val modeLabel = if (isRemote5g) "5G/WireGuard" else "Wi-Fi"
                    val connectTimeoutMs = if (isRemote5g) 3500 else 2500
                    try {
                        notifyStatus("Connecting via $modeLabel ($candidateHost:$targetPort)...")
                        val sock = Socket()
                        sock.tcpNoDelay = true
                        sock.keepAlive = true
                        sock.connect(InetSocketAddress(candidateHost, targetPort), connectTimeoutMs)
                        sock.soTimeout = 30000
                        socket = sock
                        currentHost = candidateHost
                        val rawOut = sock.getOutputStream()
                        tcpOut = rawOut
                        writer = BufferedWriter(OutputStreamWriter(rawOut, Charsets.UTF_8))
                        val rawIn = BufferedInputStream(sock.getInputStream())
                        controlChannel = null
                        sessionKeys = null
                        pendingPin = pin

                        val deviceName = "${Build.MANUFACTURER} ${Build.MODEL}".trim()
                        val useV2 = SecureChannelV2.supportsNativeX25519()
                        val kp = if (useV2) runCatching { SecureChannelV2.generateKeyPair() }.getOrNull() else null
                        pendingKeyPair = kp
                        val pubB64 = kp?.let { Base64.encodeToString(SecureChannelV2.rawPublicKeyBytes(it), Base64.NO_WRAP) }
                        sendRaw(
                            Protocol.pairRequest(
                                deviceName,
                                deviceId,
                                pin,
                                savedToken,
                                protocolVersion = if (pubB64 != null) SecureChannelV2.PROTOCOL_VERSION else null,
                                clientPubkey = pubB64
                            )
                        )
                        connectedAny = true

                        while (running.get()) {
                            val activeCh = controlChannel
                            val line = if (activeCh != null) {
                                val frame = SecureChannelV2.readFrame(rawIn) ?: break
                                val plain = activeCh.openFrame(frame)
                                String(plain, Charsets.UTF_8).trimEnd('\n')
                            } else {
                                readLineBytes(rawIn) ?: break
                            }
                            handleIncomingLine(appContext, line)
                        }
                    } catch (e: Exception) {
                        Log.w(TAG, "$modeLabel connection ($candidateHost) failed: ${e.message}")
                    } finally {
                        connected.set(false)
                        controlChannel = null
                        sessionKeys = null
                        pendingKeyPair = null
                        tcpOut = null
                        CallAudioStreamer.stop()
                        closeSocket()
                    }
                }

                // 2. Automatic Bluetooth LE (GATT) + Classic RFCOMM Fallback
                // Skip Bluetooth entirely when a WireGuard/VPN tunnel is active — retry TCP instead.
                if (running.get() && !connectedAny && tunnelActive) {
                    notifyStatus("WireGuard/VPN active — retrying TCP (Bluetooth fallback skipped)")
                } else if (running.get() && !connectedAny) {
                    notifyStatus("Wi-Fi unavailable — trying Bluetooth LE...")
                    var lastBtMsg: String? = null
                    val bleOk = BleGattTransport.connectAndRun(
                        context = appContext,
                        runningFlag = running,
                        onStatus = { msg ->
                            lastBtMsg = msg
                            notifyStatus(msg)
                        },
                        onConnectedReady = { bleName ->
                            val deviceName = "${Build.MANUFACTURER} ${Build.MODEL}".trim()
                            sendRaw(Protocol.pairRequest(deviceName, deviceId, pin, savedToken))
                            notifyStatus("Bluetooth LE linked — authenticating ($bleName)...")
                        },
                        onLineReceived = { line ->
                            handleIncomingLine(appContext, line)
                        }
                    )
                    connected.set(false)
                    BleGattTransport.close()

                    if (!bleOk && running.get()) {
                        val btOk = BluetoothTransport.connectToPairedMac(
                            context = appContext,
                            preferredAddress = null,
                            onStatus = { msg ->
                                lastBtMsg = msg
                                notifyStatus(msg)
                            }
                        ) { btReader, btWriter, btName ->
                            writer = btWriter
                            val deviceName = "${Build.MANUFACTURER} ${Build.MODEL}".trim()
                            sendRaw(Protocol.pairRequest(deviceName, deviceId, pin, savedToken))
                            notifyStatus("Bluetooth linked — authenticating ($btName)...")
                            while (running.get()) {
                                val line = btReader.readLine() ?: break
                                handleIncomingLine(appContext, line)
                            }
                        }
                        if (!btOk && lastBtMsg == null) {
                            notifyStatus("Disconnected (Wi-Fi & Bluetooth unreachable)")
                        }
                        connected.set(false)
                        BluetoothTransport.close()
                    }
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
        MacDiscovery.stop()
        CallAudioStreamer.stop()
        FileTransferClient.stopReceiver()
        BleGattTransport.close()
        BluetoothTransport.close()
        closeSocket()
        notifyStatus("Disconnected")
    }

    fun sendJsonLine(json: String) {
        if (!connected.get()) return
        sendExecutor.execute {
            sendRaw(json)
        }
    }

    private fun readLineBytes(input: java.io.InputStream): String? {
        val baos = ByteArrayOutputStream()
        while (true) {
            val b = input.read()
            if (b == -1) return if (baos.size() > 0) baos.toString("UTF-8") else null
            if (b == '\n'.code) return baos.toString("UTF-8")
            if (b != '\r'.code) baos.write(b)
            if (baos.size() > 16 * 1024 * 1024) return null
        }
    }

    private fun sendRaw(json: String) {
        try {
            if (BleGattTransport.isConnected()) {
                BleGattTransport.sendLine(json)
                return
            }
            val ch = controlChannel
            val out = tcpOut
            if (ch != null && out != null) {
                val frame = ch.sealFrame((json + "\n").toByteArray(Charsets.UTF_8))
                synchronized(out) {
                    out.write(frame)
                    out.flush()
                }
                return
            }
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
                    // Activate SecureChannel v2 if server negotiated protocol_version 2.
                    val serverVer = payload.optInt("protocol_version", 0)
                    val serverPubB64 = payload.optString("server_pubkey", "")
                    val kdfContext = payload.optString("kdf_context", "pin")
                    val kp = pendingKeyPair
                    if (serverVer == SecureChannelV2.PROTOCOL_VERSION && serverPubB64.isNotEmpty() && kp != null) {
                        runCatching {
                            val serverPubBytes = Base64.decode(serverPubB64, Base64.NO_WRAP)
                            val secret = SecureChannelV2.computeSharedSecret(kp, serverPubBytes)
                            val kdfSecret = if (kdfContext == "token" && token.isNotEmpty()) token else pendingPin
                            val keys = SecureChannelV2.deriveAllChannelKeys(secret, kdfSecret)
                            sessionKeys = keys
                            controlChannel = SecureChannelV2(keys.control, isServer = false)
                        }.onFailure {
                            Log.e(TAG, "SecureChannel v2 negotiation failed: ${it.message}")
                        }
                    }
                    pendingKeyPair = null
                    val ackIp = payload.optString("mac_ip", "")
                    if (currentHost.isEmpty() && ackIp.isNotEmpty() && ackIp != "127.0.0.1") {
                        currentHost = ackIp
                    }
                    connected.set(true)
                    val encTag = if (controlChannel != null) " (AES-256-GCM)" else ""
                    notifyStatus("Connected to $macName$encTag")
                    sendExecutor.execute {
                        val isBle = BleGattTransport.isConnected()
                        val sms = SmsRepository.readRecentSms(context, if (isBle) 30 else 200)
                        if (sms.isNotEmpty()) sendRaw(Protocol.smsHistory(sms))
                        val contacts = ContactsAndPhotosRepo.readContacts(context, if (isBle) 80 else 500)
                        if (contacts.isNotEmpty()) sendRaw(Protocol.contactsSync(contacts))
                        if (!isBle) {
                            val photos = ContactsAndPhotosRepo.readRecentPhotos(context, 36, compactForBle = false)
                            if (photos.isNotEmpty()) sendRaw(Protocol.photosList(photos))
                        } else {
                            // Keep BLE control lane responsive; send a compact preview batch.
                            val photos = ContactsAndPhotosRepo.readRecentPhotos(context, 6, compactForBle = true)
                            if (photos.isNotEmpty()) sendRaw(Protocol.photosList(photos))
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
            "request_contacts" -> {
                sendExecutor.execute {
                    val contacts = ContactsAndPhotosRepo.readContacts(context, 500)
                    sendRaw(Protocol.contactsSync(contacts))
                }
            }
            "request_photos" -> {
                val limit = payload.optInt("limit", 36)
                sendExecutor.execute {
                    val isBle = BleGattTransport.isConnected()
                    val photos = ContactsAndPhotosRepo.readRecentPhotos(
                        context,
                        if (isBle) minOf(limit, 8) else limit,
                        compactForBle = isBle
                    )
                    sendRaw(Protocol.photosList(photos))
                }
            }
            "request_full_photo" -> {
                val photoId = payload.optString("photo_id")
                sendExecutor.execute {
                    val pair = ContactsAndPhotosRepo.readFullPhoto(context, photoId)
                    if (pair != null) {
                        sendRaw(Protocol.photoFull(photoId, pair.first, pair.second))
                    }
                }
            }
            "make_call" -> {
                val number = payload.optString("phone_number")
                if (number.isNotEmpty()) placeCall(context, number)
            }
            "call_action" -> {
                handleCallAction(context, payload.optString("action"))
            }
            "audio_control" -> {
                val enabled = payload.optBoolean("enabled", false)
                if (enabled) {
                    CallAudioStreamer.start(context, currentHost)
                } else {
                    CallAudioStreamer.stop()
                }
            }
            "bt_audio_chunk" -> {
                val b64 = payload.optString("pcm_base64")
                if (b64.isNotEmpty()) {
                    val bytes = runCatching { android.util.Base64.decode(b64, android.util.Base64.DEFAULT) }.getOrNull()
                    if (bytes != null) CallAudioStreamer.feedIncomingAudio(bytes)
                }
            }
            "clipboard_update" -> {
                val text = payload.optString("text")
                if (text.isNotEmpty()) {
                    mainHandler.post {
                        runCatching {
                            val cb = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                            cb.setPrimaryClip(ClipData.newPlainText("Mac Clipboard", text))
                            notifyStatus("Clipboard updated from Mac")
                        }
                    }
                }
            }
            "ring_phone" -> {
                val active = payload.optBoolean("active", false)
                if (active) startRingtone(context) else stopRingtone(context)
            }
            "focus_sync" -> {
                val enabled = payload.optBoolean("enabled", false)
                handleFocusSync(context, enabled)
            }
            "request_camera_snap" -> {
                mainHandler.post {
                    onCameraSnapRequested?.invoke()
                    notifyStatus("Camera snap requested from Mac")
                }
            }
            "request_screen_mirror" -> {
                PhoneRemoteAccessibilityService.armMediaProjectionAutoConfirm()
                mainHandler.post {
                    onScreenMirrorRequested?.invoke()
                    notifyStatus("Screen mirror requested from Mac")
                }
            }
            "media_control" -> {
                handleMediaControl(context, payload.optString("action"))
            }
            "screen_touch" -> {
                val action = payload.optString("action")
                val x1 = payload.optDouble("x1", 0.5)
                val y1 = payload.optDouble("y1", 0.5)
                val svc = PhoneRemoteAccessibilityService.instance
                if (action == "tap") {
                    svc?.performTap(x1, y1)
                } else if (action == "swipe") {
                    val x2 = payload.optDouble("x2", x1)
                    val y2 = payload.optDouble("y2", y1)
                    svc?.performSwipe(x1, y1, x2, y2)
                }
            }
            "screen_nav" -> {
                PhoneRemoteAccessibilityService.instance?.performNav(payload.optString("action"))
            }
            "screen_mirror_control" -> {
                if (!payload.optBoolean("enabled", true)) {
                    ScreenMirrorService.activeInstance?.stopSelf()
                }
            }
            "list_files" -> {
                val path = payload.optString("path", "")
                // Run on its own thread so File Explorer never stalls behind bulk photo/SMS sync.
                Thread {
                    val isBle = BleGattTransport.isConnected()
                    val listing = FileExplorerRepo.listDirectory(path, maxEntries = if (isBle) 60 else 300)
                    val count = listing.optJSONArray("entries")?.length() ?: 0
                    Log.i(TAG, "list_files '$path' -> $count entries (ble=$isBle)")
                    sendRaw(Protocol.filesList(listing))
                }.start()
            }
            "download_file" -> {
                val path = payload.optString("path", "")
                if (path.isNotEmpty()) {
                    FileTransferClient.sendLocalFileToMac(currentHost, path) { msg ->
                        notifyStatus(msg)
                    }
                }
            }
            "bt_file_chunk" -> {
                val tid = payload.optString("transfer_id")
                val fileName = payload.optString("file_name", "file")
                val idx = payload.optInt("chunk_index", 0)
                val total = payload.optInt("total_chunks", 1)
                val b64 = payload.optString("data_base64")
                val bytes = runCatching { android.util.Base64.decode(b64, android.util.Base64.DEFAULT) }.getOrNull()
                if (tid.isNotEmpty() && bytes != null) {
                    val map = btFileBuffers.getOrPut(tid) { mutableMapOf() }
                    map[idx] = bytes
                    if (map.size >= total) {
                        btFileBuffers.remove(tid)
                        val out = java.io.ByteArrayOutputStream()
                        for (i in 0 until total) {
                            map[i]?.let { out.write(it) }
                        }
                        FileTransferClient.saveIncomingBytes(context, fileName, out.toByteArray())
                    }
                }
            }
            "dismiss_notification" -> {
                val id = payload.optString("id")
                if (id.isNotEmpty()) onDismissNotificationRequested?.invoke(id)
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
    private fun placeCall(context: Context, phoneNumber: String) {
        mainHandler.post {
            val cleanNumber = phoneNumber.trim()
            if (cleanNumber.isEmpty()) return@post
            val uri = Uri.fromParts("tel", cleanNumber, null)

            val placedViaTelecom = runCatching {
                val telecom = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                if (telecom != null) {
                    telecom.placeCall(uri, android.os.Bundle())
                    true
                } else {
                    false
                }
            }.getOrDefault(false)

            if (!placedViaTelecom) {
                runCatching {
                    val intent = Intent(Intent.ACTION_CALL, Uri.parse("tel:${Uri.encode(cleanNumber)}")).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK
                    }
                    context.startActivity(intent)
                }.onFailure {
                    Log.e(TAG, "placeCall failed: ${it.message}")
                    notifyStatus("Call failed: grant Phone permission")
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

    fun startRingtone(context: Context) {
        val appContext = context.applicationContext
        mainHandler.post {
            runCatching {
                stopRingtoneInternal(appContext)

                val am = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
                savedAlarmVolume = am.getStreamVolume(AudioManager.STREAM_ALARM)
                val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                am.setStreamVolume(AudioManager.STREAM_ALARM, maxVol, 0)

                val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)

                val mp = MediaPlayer().apply {
                    setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    setDataSource(appContext, uri)
                    isLooping = true
                    prepare()
                    start()
                }
                activePlayer = mp

                val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    (appContext.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    appContext.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                }
                activeVibrator = vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    vibrator?.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 600, 300), 0))
                } else {
                    @Suppress("DEPRECATION")
                    vibrator?.vibrate(longArrayOf(0, 600, 300), 0)
                }

                isRinging = true
                onRingStateChanged?.invoke(true)
                notifyStatus("Find My Phone: Ringing loudly!")
            }.onFailure {
                notifyStatus("Ring failed: ${it.message}")
            }
        }
    }

    fun stopRingtone(context: Context) {
        val appContext = context.applicationContext
        mainHandler.post {
            stopRingtoneInternal(appContext)
            notifyStatus("Find My Phone stopped")
        }
    }

    private fun stopRingtoneInternal(context: Context) {
        runCatching { activePlayer?.stop(); activePlayer?.release() }
        activePlayer = null
        runCatching { activeVibrator?.cancel() }
        activeVibrator = null
        savedAlarmVolume?.let { prev ->
            runCatching {
                val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
                am.setStreamVolume(AudioManager.STREAM_ALARM, prev, 0)
            }
        }
        savedAlarmVolume = null
        isRinging = false
        onRingStateChanged?.invoke(false)
    }

    private fun handleFocusSync(context: Context, enabled: Boolean) {
        runCatching {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (!nm.isNotificationPolicyAccessGranted) {
                notifyStatus("Focus Sync: Grant DND Access in setup")
                return
            }
            if (enabled) {
                nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_PRIORITY)
                notifyStatus("Focus Mode ON (Phone DND enabled)")
            } else {
                nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALL)
                notifyStatus("Focus Mode OFF")
            }
        }
    }

    private fun handleMediaControl(context: Context, action: String) {
        runCatching {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            when (action) {
                "vol_up" -> am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_RAISE, AudioManager.FLAG_SHOW_UI)
                "vol_down" -> am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_LOWER, AudioManager.FLAG_SHOW_UI)
                "play_pause" -> dispatchMediaKey(am, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE)
                "next" -> dispatchMediaKey(am, KeyEvent.KEYCODE_MEDIA_NEXT)
                "prev" -> dispatchMediaKey(am, KeyEvent.KEYCODE_MEDIA_PREVIOUS)
            }
        }
    }

    private fun dispatchMediaKey(am: AudioManager, keyCode: Int) {
        am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
        am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, keyCode))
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
