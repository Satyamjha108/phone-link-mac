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
import android.widget.Switch
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.phonelink.mac.ui.theme.AppTheme
import com.phonelink.mac.ui.theme.attachTactilePress
import java.io.File

class MainActivity : AppCompatActivity() {

    private lateinit var theme: AppTheme
    private lateinit var statusText: TextView
    private lateinit var statusDot: View
    private lateinit var stopRingBtn: Button
    private lateinit var hostInput: EditText
    private lateinit var remoteHostInput: EditText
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
        theme = AppTheme(this)

        val outer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(theme.bgCanvas)
        }

        // Sticky Header Bar with scroll-triggered 1px hairline divider
        val stickyHeader = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(theme.dp(18f), theme.dp(18f), theme.dp(18f), theme.dp(12f))
            setBackgroundColor(theme.bgCanvas)
        }
        val titleStack = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        val headerTitle = TextView(this).apply {
            text = "Phone Link"
            textSize = 20f
            setTextColor(theme.textPrimary)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            letterSpacing = -0.02f
        }
        val headerSubtitle = TextView(this).apply {
            text = "Local Wi-Fi · SecureChannel v2 · BLE Fallback"
            textSize = 11.5f
            setTextColor(theme.textSecondary)
            setPadding(0, theme.dp(2f), 0, 0)
        }
        titleStack.addView(headerTitle)
        titleStack.addView(headerSubtitle)
        stickyHeader.addView(titleStack)

        val headerHairline = View(this).apply {
            setBackgroundColor(theme.borderHairline)
            alpha = 0f
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, maxOf(1, theme.dp(0.75f)))
        }

        val scroll = ScrollView(this).apply {
            setBackgroundColor(theme.bgCanvas)
            isVerticalScrollBarEnabled = false
        }
        scroll.setOnScrollChangeListener { _, _, scrollY, _, _ ->
            val targetAlpha = (scrollY / theme.dp(20f).toFloat()).coerceIn(0f, 1f)
            headerHairline.alpha = targetAlpha
        }

        val rootLayout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(theme.dp(16f), theme.dp(10f), theme.dp(16f), theme.dp(28f))
        }

        // Status Card (neutral hairline surface + 7dp semantic dot)
        val statusCard = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(theme.dp(14f), theme.dp(12f), theme.dp(14f), theme.dp(12f))
            background = theme.hairlineCard(12f, theme.surfacePrimary, theme.borderHairline)
        }
        statusDot = View(this).apply {
            val sz = theme.dp(7.5f)
            layoutParams = LinearLayout.LayoutParams(sz, sz).apply { rightMargin = theme.dp(10f) }
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(theme.semanticAmber)
            }
        }
        statusText = TextView(this).apply {
            text = "Status: Disconnected"
            textSize = 13f
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            fontFeatureSettings = "tnum"
            setTextColor(theme.textPrimary)
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        statusCard.addView(statusDot)
        statusCard.addView(statusText)

        stopRingBtn = primaryButton("Stop Ringing", theme.semanticCrimson) {
            PhoneLinkClient.stopRingtone(this)
        }.apply {
            visibility = if (PhoneLinkClient.isRinging) View.VISIBLE else View.GONE
        }

        val prefs = getSharedPreferences("phone_link_ui", Context.MODE_PRIVATE)
        val syncPrefs = getSharedPreferences("phone_link_prefs", Context.MODE_PRIVATE)
        val inputCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(theme.dp(16f), theme.dp(14f), theme.dp(16f), theme.dp(16f))
            background = theme.hairlineCard(12f, theme.surfacePrimary, theme.borderHairline)
        }
        inputCard.addView(sectionLabel("PAIR & CONNECT"))

        hostInput = styledInput("Mac IP (e.g. 192.168.1.42)", prefs.getString("host", "") ?: "")
        remoteHostInput = styledInput(
            "5G WireGuard IP (optional, e.g. 10.77.77.2)",
            prefs.getString("remote_host", syncPrefs.getString("remote_host", "") ?: "") ?: ""
        )
        portInput = styledInput("Port (default 48721)", prefs.getString("port", "48721") ?: "48721")
        pinInput = styledInput("6-digit Pairing PIN", prefs.getString("pin", "") ?: "")

        val lowLatencySwitch = Switch(this).apply {
            text = "Low-Latency 5G Adaptive Cast"
            textSize = 12.5f
            setTextColor(theme.textSecondary)
            isChecked = syncPrefs.getBoolean("low_latency_mirror", false)
            setPadding(theme.dp(2f), theme.dp(10f), theme.dp(2f), theme.dp(6f))
            setOnCheckedChangeListener { _, checked ->
                syncPrefs.edit().putBoolean("low_latency_mirror", checked).apply()
            }
        }

        val connectBtn = primaryButton("Connect to Mac", theme.accentCobalt) {
            val host = hostInput.text.toString().trim()
            val remoteHost = remoteHostInput.text.toString().trim()
            val port = portInput.text.toString().trim().toIntOrNull() ?: 48721
            val pin = pinInput.text.toString().trim()
            if (host.isEmpty() && remoteHost.isEmpty()) {
                updateStatus("Enter your Mac's Wi-Fi IP or 5G WireGuard IP first", "#F59E0B")
                return@primaryButton
            }
            prefs.edit()
                .putString("host", host)
                .putString("remote_host", remoteHost)
                .putString("port", "$port")
                .putString("pin", pin)
                .apply()
            syncPrefs.edit().putString("remote_host", remoteHost).apply()

            val svcIntent = Intent(this@MainActivity, PhoneLinkForegroundService::class.java).apply {
                putExtra(PhoneLinkForegroundService.EXTRA_HOST, host)
                putExtra(PhoneLinkForegroundService.EXTRA_REMOTE_HOST, remoteHost)
                putExtra(PhoneLinkForegroundService.EXTRA_PORT, port)
                putExtra(PhoneLinkForegroundService.EXTRA_PIN, pin)
            }
            try {
                ContextCompat.startForegroundService(this@MainActivity, svcIntent)
            } catch (e: Exception) {
                updateStatus("Could not start service (${e.message})", "#EF4444")
            }
        }

        val connectBtBtn = secondaryButton("Connect via Bluetooth (BLE Fallback)") {
            if (!BleGattTransport.hasBlePermissions(this@MainActivity)) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    ActivityCompat.requestPermissions(
                        this@MainActivity,
                        arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN),
                        102
                    )
                } else {
                    ActivityCompat.requestPermissions(
                        this@MainActivity,
                        arrayOf(Manifest.permission.ACCESS_FINE_LOCATION),
                        102
                    )
                }
                updateStatus("Allow Bluetooth permissions, then tap Connect via Bluetooth again", "#F59E0B")
                return@secondaryButton
            }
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

        val disconnectBtn = secondaryButton("Disconnect") {
            runCatching {
                stopService(Intent(this@MainActivity, PhoneLinkForegroundService::class.java))
            }
        }

        inputCard.addView(hostInput)
        inputCard.addView(spacer(theme.dp(8f)))
        inputCard.addView(remoteHostInput)
        inputCard.addView(spacer(theme.dp(8f)))
        inputCard.addView(portInput)
        inputCard.addView(spacer(theme.dp(8f)))
        inputCard.addView(pinInput)
        inputCard.addView(lowLatencySwitch)
        inputCard.addView(connectBtn)
        inputCard.addView(connectBtBtn)
        inputCard.addView(disconnectBtn)

        val toolsCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(theme.dp(16f), theme.dp(14f), theme.dp(16f), theme.dp(16f))
            background = theme.hairlineCard(12f, theme.surfacePrimary, theme.borderHairline)
        }
        toolsCard.addView(sectionLabel("CAST, SCAN & SHARE"))

        val screenCastBtn = primaryButton("Cast Screen + Audio to Mac", theme.accentCobalt) {
            val host = PhoneLinkClient.currentHost.ifEmpty { hostInput.text.toString().trim() }
            if (host.isEmpty() && !PhoneLinkClient.isConnected()) {
                updateStatus("Connect to Mac first before casting screen", "#F59E0B")
                return@primaryButton
            }
            pendingAudioOnlyCast = false
            runCatching {
                val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                screenCaptureLauncher.launch(mgr.createScreenCaptureIntent())
            }
        }

        val audioOnlyBtn = secondaryButton("Stream Phone Audio Only") {
            val host = PhoneLinkClient.currentHost.ifEmpty { hostInput.text.toString().trim() }
            if (host.isEmpty()) {
                updateStatus("Connect to Mac first before streaming audio", "#F59E0B")
                return@secondaryButton
            }
            pendingAudioOnlyCast = true
            runCatching {
                val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                screenCaptureLauncher.launch(mgr.createScreenCaptureIntent())
            }
        }

        val snapDocBtn = secondaryButton("Snap Document / Photo") {
            launchCameraSnap()
        }

        val sendFileBtn = secondaryButton("Send File / Photo to Mac") {
            runCatching { filePicker.launch(arrayOf("*/*")) }
        }

        val sendClipBtn = secondaryButton("Send Clipboard to Mac") {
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
            setPadding(theme.dp(16f), theme.dp(14f), theme.dp(16f), theme.dp(16f))
            background = theme.hairlineCard(12f, theme.surfacePrimary, theme.borderHairline)
        }
        permsCard.addView(sectionLabel("PERMISSIONS & SETUP"))

        val notifAccessBtn = secondaryButton("1. Notification Access") {
            runCatching { startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)) }
        }
        val permsBtn = secondaryButton("2. Calls, SMS, Camera & Photos") {
            requestNeededPermissions()
        }
        val accessBtn = secondaryButton("3. Remote Touch Control") {
            runCatching { startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)) }
        }
        val allFilesBtn = secondaryButton("4. All Files Access") {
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
        val dndAccessBtn = secondaryButton("5. Do Not Disturb (Focus Sync)") {
            runCatching { startActivity(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)) }
        }
        val rootBtn = secondaryButton("6. Root (su) Auto-Setup & Call Audio") {
            Thread {
                val ok = RootHelper.grantAllViaRoot(this@MainActivity)
                runOnUiThread {
                    updateStatus(
                        if (ok) "Root (su) granted — all permissions, Notifications & Touch enabled" else "Root (su) denied or unavailable",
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
            text = "Satyam Kumar · Phone Link v2.0"
            textSize = 11f
            gravity = Gravity.CENTER
            setTextColor(theme.textTertiary)
            setPadding(0, theme.dp(20f), 0, theme.dp(8f))
        }

        rootLayout.addView(statusCard)
        rootLayout.addView(stopRingBtn)
        rootLayout.addView(spacer(theme.dp(14f)))
        rootLayout.addView(inputCard)
        rootLayout.addView(spacer(theme.dp(14f)))
        rootLayout.addView(toolsCard)
        rootLayout.addView(spacer(theme.dp(14f)))
        rootLayout.addView(permsCard)
        rootLayout.addView(footer)
        scroll.addView(rootLayout)

        outer.addView(stickyHeader)
        outer.addView(headerHairline)
        outer.addView(scroll, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
        setContentView(outer)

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
        PhoneLinkClient.onScreenMirrorRequested = {
            runOnUiThread {
                pendingAudioOnlyCast = false
                PhoneRemoteAccessibilityService.armMediaProjectionAutoConfirm()
                runCatching {
                    val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                    screenCaptureLauncher.launch(mgr.createScreenCaptureIntent())
                }
            }
        }

        startBonjourDiscovery()
        RootHelper.autoApplyIfPreviouslyGranted(this)
    }

    private fun updateStatus(msg: String, hexColor: String) {
        statusText.text = msg
        val dotColor = when (hexColor.uppercase()) {
            "#10B981" -> theme.semanticSage
            "#EF4444" -> theme.semanticCrimson
            "#F59E0B" -> theme.semanticAmber
            else -> theme.accentCobalt
        }
        (statusDot.background as? GradientDrawable)?.setColor(dotColor)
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

    private fun sectionLabel(title: String): TextView {
        return TextView(this).apply {
            text = title
            textSize = 10.5f
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            letterSpacing = 0.08f
            setTextColor(theme.textTertiary)
            setPadding(0, 0, 0, theme.dp(10f))
        }
    }

    private fun styledInput(hintText: String, initial: String): EditText {
        return EditText(this).apply {
            hint = hintText
            setHintTextColor(theme.textTertiary)
            setTextColor(theme.textPrimary)
            textSize = 13.5f
            fontFeatureSettings = "tnum"
            setText(initial)
            setPadding(theme.dp(12f), theme.dp(10f), theme.dp(12f), theme.dp(10f))
            background = theme.hairlineCard(8f, theme.surfaceSecondary, theme.borderHairline)
        }
    }

    private fun primaryButton(label: String, fillColor: Int, onClick: () -> Unit): Button {
        return Button(this).apply {
            text = label
            textSize = 13f
            setTextColor(Color.WHITE)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            isAllCaps = false
            stateListAnimator = null
            elevation = 0f
            background = theme.hairlineCard(9f, fillColor, Color.TRANSPARENT)
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, theme.dp(8f), 0, 0) }
            layoutParams = lp
            setPadding(theme.dp(12f), theme.dp(10f), theme.dp(12f), theme.dp(10f))
            attachTactilePress(theme, haptic = true)
            setOnClickListener { onClick() }
        }
    }

    private fun secondaryButton(label: String, onClick: () -> Unit): Button {
        return Button(this).apply {
            text = label
            textSize = 13f
            setTextColor(theme.textPrimary)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            isAllCaps = false
            stateListAnimator = null
            elevation = 0f
            background = theme.hairlineCard(9f, theme.surfaceSecondary, theme.borderHairline)
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, theme.dp(7f), 0, 0) }
            layoutParams = lp
            setPadding(theme.dp(12f), theme.dp(10f), theme.dp(12f), theme.dp(10f))
            attachTactilePress(theme, haptic = true)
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
