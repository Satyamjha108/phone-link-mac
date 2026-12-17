package com.phonelink.mac

import android.Manifest
import android.app.AlertDialog
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import java.io.File

class MainActivity : AppCompatActivity() {

    private lateinit var statusText: TextView
    private lateinit var stopRingBtn: Button
    private lateinit var hostInput: EditText
    private lateinit var portInput: EditText
    private lateinit var pinInput: EditText

    private var nsdManager: NsdManager? = null
    private var discoveryListener: NsdManager.DiscoveryListener? = null
    private var pendingCameraUri: Uri? = null
    private var pendingAudioOnlyCast = false

    private val filePicker = registerForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        val host = PhoneLinkClient.currentHost.ifEmpty { hostInput.text.toString().trim() }
        if (host.isEmpty() && !PhoneLinkClient.isConnected()) {
            updateStatus("Connect to Mac first before sending files", "#F59E0B")
            return@registerForActivityResult
        }
        uris.forEach { uri ->
            FileTransferClient.sendFileToMac(this, host, uri) { msg ->
                runOnUiThread { updateStatus(msg, "#10B981") }
            }
        }
    }

    private val cameraLauncher = registerForActivityResult(ActivityResultContracts.TakePicture()) { success ->
        val uri = pendingCameraUri
        val host = PhoneLinkClient.currentHost.ifEmpty { hostInput.text.toString().trim() }
        if (success && uri != null && (host.isNotEmpty() || PhoneLinkClient.isConnected())) {
            FileTransferClient.sendFileToMac(this, host, uri) { msg ->
                runOnUiThread { updateStatus("Scan sent! $msg", "#10B981") }
            }
        }
    }

    private val screenCaptureLauncher = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val data = result.data
        val host = PhoneLinkClient.currentHost.ifEmpty { hostInput.text.toString().trim() }
        if (result.resultCode == RESULT_OK && data != null && (host.isNotEmpty() || PhoneLinkClient.isConnected())) {
            val intent = Intent(this, ScreenMirrorService::class.java).apply {
                putExtra(ScreenMirrorService.EXTRA_RESULT_CODE, result.resultCode)
                putExtra(ScreenMirrorService.EXTRA_DATA, data)
                putExtra(ScreenMirrorService.EXTRA_HOST, host)
                putExtra(ScreenMirrorService.EXTRA_AUDIO_ONLY, pendingAudioOnlyCast)
            }
            runCatching { ContextCompat.startForegroundService(this, intent) }
            updateStatus(if (pendingAudioOnlyCast) "Streaming phone audio -> Mac" else "Casting phone screen -> Mac", "#A78BFA")
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val rootBg = GradientDrawable(
            GradientDrawable.Orientation.TL_BR,
            intArrayOf(Color.parseColor("#070B14"), Color.parseColor("#0E1526"), Color.parseColor("#07131E"))
        )

        val scroll = ScrollView(this).apply {
            background = rootBg
        }

        val rootLayout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(40, 64, 40, 48)
        }

        // Pro Admin Header Card
        val headerCard = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(28, 24, 28, 24)
            background = cardDrawable("#11192C", "#253454")
        }
        val avatar = TextView(this).apply {
            text = "SK"
            textSize = 18f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            width = 112
            height = 112
            background = GradientDrawable(
                GradientDrawable.Orientation.TL_BR,
                intArrayOf(Color.parseColor("#06B6D4"), Color.parseColor("#6366F1"))
            ).apply { cornerRadius = 56f }
        }
        val headerInfo = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(26, 0, 0, 0)
        }
        val title = TextView(this).apply {
            text = "Phone Link for Mac"
            textSize = 21f
            setTextColor(Color.WHITE)
            typeface = Typeface.DEFAULT_BOLD
        }
        val adminSubtitle = TextView(this).apply {
            text = "Admin: Satyam Kumar  •  v1.0"
            textSize = 12.5f
            setTextColor(Color.parseColor("#38BDF8"))
            setPadding(0, 4, 0, 0)
        }
        val privacyTag = TextView(this).apply {
            text = "Local Wi-Fi • Auto-OTP • Screen Cast • Focus"
            textSize = 11f
            setTextColor(Color.parseColor("#94A3B8"))
            setPadding(0, 2, 0, 0)
        }
        headerInfo.addView(title)
        headerInfo.addView(adminSubtitle)
        headerInfo.addView(privacyTag)
        headerCard.addView(avatar)
        headerCard.addView(headerInfo)

        statusText = TextView(this).apply {
            text = "●  Status: Disconnected"
            textSize = 13.5f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.parseColor("#38BDF8"))
            setPadding(26, 18, 26, 18)
            background = cardDrawable("#0F172A", "#1E293B")
        }

        stopRingBtn = gradientButton("STOP FIND MY PHONE RINGING", "#EF4444", "#B91C1C") {
            PhoneLinkClient.stopRingtone(this)
        }.apply {
            visibility = if (PhoneLinkClient.isRinging) View.VISIBLE else View.GONE
        }

        val prefs = getSharedPreferences("phone_link_ui", Context.MODE_PRIVATE)
        val inputCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(28, 24, 28, 26)
            background = cardDrawable("#11192C", "#22314F")
        }
        inputCard.addView(sectionLabel("PAIR & CONNECT", "#38BDF8"))

        hostInput = styledInput("Mac IP (e.g. 192.168.1.42)", prefs.getString("host", "") ?: "")
        portInput = styledInput("Port (default 48721)", prefs.getString("port", "48721") ?: "48721")
        pinInput = styledInput("6-digit Pairing PIN", prefs.getString("pin", "") ?: "")

        val connectBtn = gradientButton("Connect to Mac", "#0EA5E9", "#2563EB") {
            val host = hostInput.text.toString().trim()
            val port = portInput.text.toString().trim().toIntOrNull() ?: 48721
            val pin = pinInput.text.toString().trim()
            if (host.isEmpty()) {
                updateStatus("Enter your Mac's IP address first", "#F59E0B")
                return@gradientButton
            }
            prefs.edit().putString("host", host).putString("port", "$port").putString("pin", pin).apply()

            val svcIntent = Intent(this@MainActivity, PhoneLinkForegroundService::class.java).apply {
                putExtra(PhoneLinkForegroundService.EXTRA_HOST, host)
                putExtra(PhoneLinkForegroundService.EXTRA_PORT, port)
                putExtra(PhoneLinkForegroundService.EXTRA_PIN, pin)
            }
            try {
                ContextCompat.startForegroundService(this@MainActivity, svcIntent)
            } catch (e: Exception) {
                updateStatus("Could not start service (${e.message})", "#EF4444")
            }
        }

        val connectBtBtn = gradientButton("Connect via Bluetooth (No Same Wi-Fi Needed)", "#6366F1", "#4F46E5") {
            if (!BluetoothTransport.hasBluetoothPermission(this@MainActivity)) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    ActivityCompat.requestPermissions(this@MainActivity, arrayOf(Manifest.permission.BLUETOOTH_CONNECT), 102)
                }
                updateStatus("Allow Bluetooth permission, then tap Connect via Bluetooth again", "#F59E0B")
                return@gradientButton
            }
            val paired = BluetoothTransport.getPairedDevices(this@MainActivity)
            if (paired.isEmpty()) {
                updateStatus("Pair your Mac in Android Bluetooth Settings first", "#F59E0B")
                return@gradientButton
            }
            @Suppress("MissingPermission")
            val labels = paired.map { dev ->
                val tag = if (dev.bluetoothClass?.majorDeviceClass == android.bluetooth.BluetoothClass.Device.Major.COMPUTER) " [Mac/PC]" else ""
                "${dev.name ?: dev.address}$tag"
            }.toTypedArray()

            AlertDialog.Builder(this@MainActivity)
                .setTitle("Select Paired Mac")
                .setItems(labels) { _, which ->
                    val chosen = paired[which]
                    getSharedPreferences("phone_link_prefs", Context.MODE_PRIVATE)
                        .edit().putString("bt_mac_address", chosen.address).apply()
                    val pin = pinInput.text.toString().trim()
                    val port = portInput.text.toString().trim().toIntOrNull() ?: 48721
                    prefs.edit().putString("port", "$port").putString("pin", pin).apply()
                    val svcIntent = Intent(this@MainActivity, PhoneLinkForegroundService::class.java).apply {
                        putExtra(PhoneLinkForegroundService.EXTRA_HOST, "")
                        putExtra(PhoneLinkForegroundService.EXTRA_PORT, port)
                        putExtra(PhoneLinkForegroundService.EXTRA_PIN, pin)
                    }
                    try {
                        ContextCompat.startForegroundService(this@MainActivity, svcIntent)
                    } catch (e: Exception) {
                        updateStatus("Could not start Bluetooth service (${e.message})", "#EF4444")
                    }
                }
                .setNegativeButton("Cancel", null)
                .show()
        }

        val disconnectBtn = gradientButton("Disconnect", "#334155", "#1E293B") {
            runCatching {
                stopService(Intent(this@MainActivity, PhoneLinkForegroundService::class.java))
            }
        }

        inputCard.addView(hostInput)
        inputCard.addView(spacer(10))
        inputCard.addView(portInput)
        inputCard.addView(spacer(10))
        inputCard.addView(pinInput)
        inputCard.addView(connectBtn)
        inputCard.addView(connectBtBtn)
        inputCard.addView(disconnectBtn)

        val toolsCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(28, 24, 28, 26)
            background = cardDrawable("#11192C", "#22314F")
        }
        toolsCard.addView(sectionLabel("CAST, SCAN & SHARE", "#A78BFA"))

        val screenCastBtn = gradientButton("Cast Phone Screen + Audio to Mac", "#8B5CF6", "#6366F1") {
            val host = PhoneLinkClient.currentHost.ifEmpty { hostInput.text.toString().trim() }
            if (host.isEmpty() && !PhoneLinkClient.isConnected()) {
                updateStatus("Connect to Mac first before casting screen", "#F59E0B")
                return@gradientButton
            }
            pendingAudioOnlyCast = false
            runCatching {
                val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                screenCaptureLauncher.launch(mgr.createScreenCaptureIntent())
            }
        }

        val audioOnlyBtn = gradientButton("Stream Phone Audio Only -> Mac", "#0EA5E9", "#0284C7") {
            val host = PhoneLinkClient.currentHost.ifEmpty { hostInput.text.toString().trim() }
            if (host.isEmpty()) {
                updateStatus("Connect to Mac first before streaming audio", "#F59E0B")
                return@gradientButton
            }
            pendingAudioOnlyCast = true
            runCatching {
                val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                screenCaptureLauncher.launch(mgr.createScreenCaptureIntent())
            }
        }

        val snapDocBtn = gradientButton("Snap Document / Photo -> Mac", "#06B6D4", "#0284C7") {
            launchCameraSnap()
        }

        val sendFileBtn = gradientButton("Send File / Photo to Mac", "#6366F1", "#4F46E5") {
            runCatching { filePicker.launch(arrayOf("*/*")) }
        }

        val sendClipBtn = gradientButton("Send Clipboard -> Mac", "#10B981", "#059669") {
            runCatching {
                val cb = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                val text = cb.primaryClip?.getItemAt(0)?.coerceToText(this)?.toString().orEmpty()
                if (text.isNotEmpty()) {
                    PhoneLinkClient.sendJsonLine(Protocol.clipboardUpdate(text))
                    updateStatus("Sent clipboard to Mac", "#10B981")
                } else {
                    updateStatus("Clipboard is empty", "#F59E0B")
                }
            }
        }

        toolsCard.addView(screenCastBtn)
        toolsCard.addView(audioOnlyBtn)
        toolsCard.addView(snapDocBtn)
        toolsCard.addView(sendFileBtn)
        toolsCard.addView(sendClipBtn)

        val permsCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(28, 24, 28, 26)
            background = cardDrawable("#11192C", "#22314F")
        }
        permsCard.addView(sectionLabel("PERMISSIONS & SETUP", "#34D399"))

        val notifAccessBtn = gradientButton("1. Enable Notification Access", "#1E293B", "#1E293B") {
            runCatching { startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)) }
        }

        val permsBtn = gradientButton("2. Grant Calls, SMS, Camera & Photos", "#1E293B", "#1E293B") {
            requestNeededPermissions()
        }

        val accessBtn = gradientButton("3. Enable Remote Touch Control", "#1E293B", "#1E293B") {
            runCatching { startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)) }
        }

        val allFilesBtn = gradientButton("4. Grant All Files Access", "#1E293B", "#1E293B") {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                runCatching {
                    val intent = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:$packageName"))
                    startActivity(intent)
                }.onFailure {
                    runCatching { startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)) }
                }
            } else {
                requestNeededPermissions()
            }
        }

        val dndAccessBtn = gradientButton("5. Grant DND Access (Focus Sync)", "#1E293B", "#1E293B") {
            runCatching { startActivity(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)) }
        }

        val rootBtn = gradientButton("6. Grant Root (su) Call Audio Access", "#B45309", "#92400E") {
            Thread {
                val ok = runCatching {
                    val proc = Runtime.getRuntime().exec(
                        arrayOf(
                            "su", "-c",
                            "pm grant $packageName android.permission.RECORD_AUDIO; " +
                            "pm grant $packageName android.permission.READ_PHONE_STATE; " +
                            "pm grant $packageName android.permission.READ_CALL_LOG; " +
                            "pm grant $packageName android.permission.ANSWER_PHONE_CALLS; " +
                            "pm grant $packageName android.permission.CALL_PHONE; " +
                            "id"
                        )
                    )
                    proc.waitFor() == 0
                }.getOrDefault(false)
                runOnUiThread {
                    updateStatus(
                        if (ok) "Root (su) granted — VOICE_CALL capture enabled" else "Root (su) denied or unavailable",
                        if (ok) "#10B981" else "#F59E0B"
                    )
                }
            }.start()
        }

        permsCard.addView(notifAccessBtn)
        permsCard.addView(permsBtn)
        permsCard.addView(accessBtn)
        permsCard.addView(allFilesBtn)
        permsCard.addView(dndAccessBtn)
        permsCard.addView(rootBtn)

        val footer = TextView(this).apply {
            text = "Admin: Satyam Kumar • Phone Link for Mac v1.0"
            textSize = 12f
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor("#64748B"))
            setPadding(0, 28, 0, 16)
        }

        rootLayout.addView(headerCard)
        rootLayout.addView(spacer(16))
        rootLayout.addView(statusText)
        rootLayout.addView(stopRingBtn)
        rootLayout.addView(spacer(18))
        rootLayout.addView(inputCard)
        rootLayout.addView(spacer(18))
        rootLayout.addView(toolsCard)
        rootLayout.addView(spacer(18))
        rootLayout.addView(permsCard)
        rootLayout.addView(footer)
        scroll.addView(rootLayout)
        setContentView(scroll)

        PhoneLinkClient.onStatusChanged = { status ->
            runOnUiThread {
                val color = when {
                    status.contains("Connected") -> "#10B981"
                    status.contains("rejected") || status.contains("failed") -> "#EF4444"
                    else -> "#38BDF8"
                }
                updateStatus(status, color)
            }
        }
        PhoneLinkClient.onRingStateChanged = { ringing ->
            runOnUiThread { stopRingBtn.visibility = if (ringing) View.VISIBLE else View.GONE }
        }
        PhoneLinkClient.onCameraSnapRequested = {
            runOnUiThread { launchCameraSnap() }
        }

        startBonjourDiscovery()
    }

    private fun updateStatus(msg: String, hexColor: String) {
        statusText.text = "●  $msg"
        statusText.setTextColor(Color.parseColor(hexColor))
    }

    private fun launchCameraSnap() {
        val host = PhoneLinkClient.currentHost.ifEmpty { hostInput.text.toString().trim() }
        if (host.isEmpty() && !PhoneLinkClient.isConnected()) {
            updateStatus("Connect to Mac first before snapping a document", "#F59E0B")
            return
        }
        runCatching {
            val file = File(cacheDir, "Scan_${System.currentTimeMillis()}.jpg")
            val uri = FileProvider.getUriForFile(this, "${packageName}.fileprovider", file)
            pendingCameraUri = uri
            cameraLauncher.launch(uri)
        }.onFailure {
            updateStatus("Grant Camera permission first (${it.message})", "#EF4444")
        }
    }

    private fun sectionLabel(title: String, hexColor: String): TextView {
        return TextView(this).apply {
            text = title
            textSize = 11.5f
            typeface = Typeface.DEFAULT_BOLD
            letterSpacing = 0.08f
            setTextColor(Color.parseColor(hexColor))
            setPadding(0, 0, 0, 14)
        }
    }

    private fun cardDrawable(fillHex: String, strokeHex: String): GradientDrawable {
        return GradientDrawable().apply {
            cornerRadius = 32f
            setColor(Color.parseColor(fillHex))
            setStroke(2, Color.parseColor(strokeHex))
        }
    }

    private fun styledInput(hintText: String, initial: String): EditText {
        return EditText(this).apply {
            hint = hintText
            setHintTextColor(Color.parseColor("#64748B"))
            setTextColor(Color.WHITE)
            setText(initial)
            setPadding(28, 24, 28, 24)
            background = GradientDrawable().apply {
                cornerRadius = 20f
                setColor(Color.parseColor("#0A101F"))
                setStroke(2, Color.parseColor("#1E293B"))
            }
        }
    }

    private fun gradientButton(label: String, startHex: String, endHex: String, onClick: () -> Unit): Button {
        return Button(this).apply {
            text = label
            setTextColor(Color.WHITE)
            typeface = Typeface.DEFAULT_BOLD
            isAllCaps = false
            background = GradientDrawable(
                GradientDrawable.Orientation.LEFT_RIGHT,
                intArrayOf(Color.parseColor(startHex), Color.parseColor(endHex))
            ).apply {
                cornerRadius = 22f
            }
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, 14, 0, 0) }
            layoutParams = lp
            setOnClickListener { onClick() }
        }
    }

    private fun spacer(heightPx: Int): TextView = TextView(this).apply { height = heightPx }

    private fun requestNeededPermissions() {
        val perms = mutableListOf(
            Manifest.permission.READ_PHONE_STATE,
            Manifest.permission.READ_CALL_LOG,
            Manifest.permission.CALL_PHONE,
            Manifest.permission.READ_CONTACTS,
            Manifest.permission.READ_SMS,
            Manifest.permission.SEND_SMS,
            Manifest.permission.RECEIVE_SMS,
            Manifest.permission.RECORD_AUDIO,
            Manifest.permission.CAMERA
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            perms.add(Manifest.permission.ANSWER_PHONE_CALLS)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            perms.add(Manifest.permission.BLUETOOTH_CONNECT)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            perms.add(Manifest.permission.POST_NOTIFICATIONS)
            perms.add(Manifest.permission.READ_MEDIA_IMAGES)
        } else {
            perms.add(Manifest.permission.READ_EXTERNAL_STORAGE)
        }
        val missing = perms.filter {
            ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) {
            updateStatus("All permissions granted!", "#10B981")
        } else {
            runCatching {
                ActivityCompat.requestPermissions(this, missing.toTypedArray(), 101)
            }
        }
    }

    private fun startBonjourDiscovery() {
        try {
            val manager = getSystemService(Context.NSD_SERVICE) as? NsdManager ?: return
            nsdManager = manager
            val listener = object : NsdManager.DiscoveryListener {
                override fun onDiscoveryStarted(regType: String) {}
                override fun onServiceFound(service: NsdServiceInfo) {
                    if (service.serviceType.contains("_phonelink._tcp")) {
                        runCatching {
                            @Suppress("DEPRECATION")
                            manager.resolveService(service, object : NsdManager.ResolveListener {
                                override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {}
                                override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
                                    @Suppress("DEPRECATION")
                                    val host = serviceInfo.host?.hostAddress ?: return
                                    val port = serviceInfo.port
                                    runOnUiThread {
                                        if (hostInput.text.isNullOrBlank()) hostInput.setText(host)
                                        portInput.setText("$port")
                                    }
                                }
                            })
                        }
                    }
                }
                override fun onServiceLost(service: NsdServiceInfo) {}
                override fun onDiscoveryStopped(serviceType: String) {}
                override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {}
                override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}
            }
            discoveryListener = listener
            manager.discoverServices("_phonelink._tcp.", NsdManager.PROTOCOL_DNS_SD, listener)
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        runCatching { discoveryListener?.let { nsdManager?.stopServiceDiscovery(it) } }
        super.onDestroy()
    }
}
