package com.phonelink.mac

import android.Manifest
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

    private val filePicker = registerForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        val host = PhoneLinkClient.currentHost.ifEmpty { hostInput.text.toString().trim() }
        if (host.isEmpty()) {
            statusText.text = "Status: Connect to Mac first before sending files"
            return@registerForActivityResult
        }
        uris.forEach { uri ->
            FileTransferClient.sendFileToMac(this, host, uri) { msg ->
                runOnUiThread { statusText.text = "Status: $msg" }
            }
        }
    }

    private val cameraLauncher = registerForActivityResult(ActivityResultContracts.TakePicture()) { success ->
        val uri = pendingCameraUri
        val host = PhoneLinkClient.currentHost.ifEmpty { hostInput.text.toString().trim() }
        if (success && uri != null && host.isNotEmpty()) {
            FileTransferClient.sendFileToMac(this, host, uri) { msg ->
                runOnUiThread { statusText.text = "Status: Scan sent! $msg" }
            }
        }
    }

    private val screenCaptureLauncher = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val data = result.data
        val host = PhoneLinkClient.currentHost.ifEmpty { hostInput.text.toString().trim() }
        if (result.resultCode == RESULT_OK && data != null && host.isNotEmpty()) {
            val intent = Intent(this, ScreenMirrorService::class.java).apply {
                putExtra(ScreenMirrorService.EXTRA_RESULT_CODE, result.resultCode)
                putExtra(ScreenMirrorService.EXTRA_DATA, data)
                putExtra(ScreenMirrorService.EXTRA_HOST, host)
            }
            runCatching { ContextCompat.startForegroundService(this, intent) }
            statusText.text = "Status: Casting phone screen to Mac"
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val rootBg = GradientDrawable(
            GradientDrawable.Orientation.TL_BR,
            intArrayOf(Color.parseColor("#060A15"), Color.parseColor("#120D29"), Color.parseColor("#071622"))
        )

        val scroll = ScrollView(this).apply {
            background = rootBg
        }

        val rootLayout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(44, 68, 44, 48)
        }

        // Pro Admin Header Card
        val headerCard = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(28, 24, 28, 24)
            background = glassCardDrawable("#131D35", "#334770")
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
            setPadding(28, 0, 0, 0)
        }
        val title = TextView(this).apply {
            text = "Phone Link for Mac"
            textSize = 21f
            setTextColor(Color.WHITE)
            typeface = Typeface.DEFAULT_BOLD
        }
        val adminSubtitle = TextView(this).apply {
            text = "Admin: Satyam Kumar  •  v3.0 Pro"
            textSize = 12.5f
            setTextColor(Color.parseColor("#38BDF8"))
            setPadding(0, 4, 0, 0)
        }
        val privacyTag = TextView(this).apply {
            text = "Local Wi-Fi Sync • Auto-OTP • Focus Sync"
            textSize = 11.5f
            setTextColor(Color.parseColor("#94A3B8"))
            setPadding(0, 2, 0, 0)
        }
        headerInfo.addView(title)
        headerInfo.addView(adminSubtitle)
        headerInfo.addView(privacyTag)
        headerCard.addView(avatar)
        headerCard.addView(headerInfo)

        statusText = TextView(this).apply {
            text = "Status: Disconnected"
            textSize = 13.5f
            setTextColor(Color.parseColor("#38BDF8"))
            setPadding(24, 18, 24, 18)
            background = glassCardDrawable("#111A30", "#2A3A5C")
        }

        stopRingBtn = styledButton("STOP FIND MY PHONE RINGING", "#DC2626") {
            PhoneLinkClient.stopRingtone(this)
        }.apply {
            visibility = if (PhoneLinkClient.isRinging) View.VISIBLE else View.GONE
        }

        val prefs = getSharedPreferences("phone_link_ui", Context.MODE_PRIVATE)
        val inputCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(30, 24, 30, 28)
            background = glassCardDrawable("#131D35", "#293856")
        }
        inputCard.addView(sectionLabel("CONNECTION"))

        hostInput = styledInput("Mac IP (e.g. 192.168.1.42)", prefs.getString("host", "") ?: "")
        portInput = styledInput("Port (default 48721)", prefs.getString("port", "48721") ?: "48721")
        pinInput = styledInput("6-digit Pairing PIN", prefs.getString("pin", "") ?: "")

        val connectBtn = styledButton("Connect to Mac", "#0EA5E9") {
            val host = hostInput.text.toString().trim()
            val port = portInput.text.toString().trim().toIntOrNull() ?: 48721
            val pin = pinInput.text.toString().trim()
            if (host.isEmpty()) {
                statusText.text = "Status: Enter your Mac's IP address first"
                return@styledButton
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
                statusText.text = "Status: Could not start service (${e.message})"
            }
        }

        val disconnectBtn = styledButton("Disconnect", "#334155") {
            runCatching {
                stopService(Intent(this@MainActivity, PhoneLinkForegroundService::class.java))
            }
        }

        inputCard.addView(hostInput)
        inputCard.addView(portInput)
        inputCard.addView(pinInput)
        inputCard.addView(connectBtn)
        inputCard.addView(disconnectBtn)

        val toolsCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(30, 24, 30, 28)
            background = glassCardDrawable("#131D35", "#293856")
        }
        toolsCard.addView(sectionLabel("CAST, SCAN & TRANSFER"))

        val screenCastBtn = styledButton("Start Screen Share (Cast to Mac)", "#7C3AED") {
            val host = PhoneLinkClient.currentHost.ifEmpty { hostInput.text.toString().trim() }
            if (host.isEmpty()) {
                statusText.text = "Status: Connect to Mac first before casting screen"
                return@styledButton
            }
            runCatching {
                val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                screenCaptureLauncher.launch(mgr.createScreenCaptureIntent())
            }
        }

        val snapDocBtn = styledButton("Snap Document / Photo -> Mac", "#0284C7") {
            launchCameraSnap()
        }

        val sendFileBtn = styledButton("Send File / Photo to Mac", "#4F46E5") {
            runCatching { filePicker.launch(arrayOf("*/*")) }
        }

        val sendClipBtn = styledButton("Send Phone Clipboard -> Mac", "#0F766E") {
            runCatching {
                val cb = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                val text = cb.primaryClip?.getItemAt(0)?.coerceToText(this)?.toString().orEmpty()
                if (text.isNotEmpty()) {
                    PhoneLinkClient.sendJsonLine(Protocol.clipboardUpdate(text))
                    statusText.text = "Status: Sent clipboard to Mac"
                } else {
                    statusText.text = "Status: Clipboard is empty"
                }
            }
        }

        toolsCard.addView(screenCastBtn)
        toolsCard.addView(snapDocBtn)
        toolsCard.addView(sendFileBtn)
        toolsCard.addView(sendClipBtn)

        val permsCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(30, 24, 30, 28)
            background = glassCardDrawable("#131D35", "#293856")
        }
        permsCard.addView(sectionLabel("PERMISSIONS & SETUP"))

        val notifAccessBtn = styledButton("1. Enable Notification Access", "#1E293B") {
            runCatching { startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)) }
        }

        val permsBtn = styledButton("2. Grant Calls, SMS, Camera & Photos", "#1E293B") {
            requestNeededPermissions()
        }

        val accessBtn = styledButton("3. Enable Remote Touch Control (Accessibility)", "#1E293B") {
            runCatching { startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)) }
        }

        val allFilesBtn = styledButton("4. Grant All Files Access (File Explorer)", "#1E293B") {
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

        val dndAccessBtn = styledButton("5. Grant DND Access (Focus Mode Sync)", "#1E293B") {
            runCatching { startActivity(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)) }
        }

        permsCard.addView(notifAccessBtn)
        permsCard.addView(permsBtn)
        permsCard.addView(accessBtn)
        permsCard.addView(allFilesBtn)
        permsCard.addView(dndAccessBtn)

        val footer = TextView(this).apply {
            text = "Admin: Satyam Kumar • Phone Link for Mac v3.0"
            textSize = 12.5f
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor("#64748B"))
            setPadding(0, 32, 0, 16)
        }

        rootLayout.addView(headerCard)
        rootLayout.addView(spacer(18))
        rootLayout.addView(statusText)
        rootLayout.addView(stopRingBtn)
        rootLayout.addView(spacer(20))
        rootLayout.addView(inputCard)
        rootLayout.addView(spacer(20))
        rootLayout.addView(toolsCard)
        rootLayout.addView(spacer(20))
        rootLayout.addView(permsCard)
        rootLayout.addView(footer)
        scroll.addView(rootLayout)
        setContentView(scroll)

        PhoneLinkClient.onStatusChanged = { status ->
            runOnUiThread { statusText.text = "Status: $status" }
        }
        PhoneLinkClient.onRingStateChanged = { ringing ->
            runOnUiThread { stopRingBtn.visibility = if (ringing) View.VISIBLE else View.GONE }
        }
        PhoneLinkClient.onCameraSnapRequested = {
            runOnUiThread { launchCameraSnap() }
        }

        startBonjourDiscovery()
    }

    private fun launchCameraSnap() {
        val host = PhoneLinkClient.currentHost.ifEmpty { hostInput.text.toString().trim() }
        if (host.isEmpty()) {
            statusText.text = "Status: Connect to Mac first before snapping a document"
            return
        }
        runCatching {
            val file = File(cacheDir, "Scan_${System.currentTimeMillis()}.jpg")
            val uri = FileProvider.getUriForFile(this, "${packageName}.fileprovider", file)
            pendingCameraUri = uri
            cameraLauncher.launch(uri)
        }.onFailure {
            statusText.text = "Status: Grant Camera permission first (${it.message})"
        }
    }

    private fun sectionLabel(title: String): TextView {
        return TextView(this).apply {
            text = title
            textSize = 11f
            typeface = Typeface.DEFAULT_BOLD
            letterSpacing = 0.08f
            setTextColor(Color.parseColor("#94A3B8"))
            setPadding(0, 0, 0, 12)
        }
    }

    private fun glassCardDrawable(fillHex: String, strokeHex: String): GradientDrawable {
        return GradientDrawable().apply {
            cornerRadius = 36f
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
            setPadding(24, 22, 24, 22)
        }
    }

    private fun styledButton(label: String, bgHex: String, onClick: () -> Unit): Button {
        return Button(this).apply {
            text = label
            setTextColor(Color.WHITE)
            isAllCaps = false
            background = GradientDrawable().apply {
                cornerRadius = 24f
                setColor(Color.parseColor(bgHex))
            }
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, 12, 0, 0) }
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
            statusText.text = "Status: All permissions granted!"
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
