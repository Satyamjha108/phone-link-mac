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
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat

class MainActivity : AppCompatActivity() {

    private lateinit var statusText: TextView
    private lateinit var hostInput: EditText
    private lateinit var portInput: EditText
    private lateinit var pinInput: EditText

    private var nsdManager: NsdManager? = null
    private var discoveryListener: NsdManager.DiscoveryListener? = null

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
            intArrayOf(Color.parseColor("#0B1020"), Color.parseColor("#181330"), Color.parseColor("#0B1B2B"))
        )

        val scroll = ScrollView(this).apply {
            background = rootBg
        }

        val rootLayout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(48, 72, 48, 48)
        }

        val title = TextView(this).apply {
            text = "Phone Link for Mac"
            textSize = 26f
            setTextColor(Color.WHITE)
            typeface = Typeface.DEFAULT_BOLD
        }
        val subtitle = TextView(this).apply {
            text = "Local Wi-Fi Sync • Zero Cloud • Private"
            textSize = 13f
            setTextColor(Color.parseColor("#94A3B8"))
            setPadding(0, 4, 0, 24)
        }

        statusText = TextView(this).apply {
            text = "Status: Disconnected"
            textSize = 14f
            setTextColor(Color.parseColor("#38BDF8"))
            setPadding(24, 18, 24, 18)
            background = glassCardDrawable("#1A2642", "#334155")
        }

        val prefs = getSharedPreferences("phone_link_ui", Context.MODE_PRIVATE)
        val inputCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(32, 28, 32, 28)
            background = glassCardDrawable("#141E36", "#2D3B59")
        }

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
            setPadding(32, 28, 32, 28)
            background = glassCardDrawable("#141E36", "#2D3B59")
        }

        val sendFileBtn = styledButton("Send File / Photo to Mac", "#6366F1") {
            runCatching { filePicker.launch(arrayOf("*/*")) }
        }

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

        val notifAccessBtn = styledButton("1. Enable Notification Access", "#1E293B") {
            runCatching {
                startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
            }.onFailure {
                statusText.text = "Status: Open Settings -> Notification Access manually"
            }
        }

        val permsBtn = styledButton("2. Grant All Permissions (Calls, SMS, Photos)", "#1E293B") {
            requestNeededPermissions()
        }

        val accessBtn = styledButton("3. Enable Remote Touch Control (Accessibility)", "#1E293B") {
            runCatching {
                startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
            }
        }

        toolsCard.addView(screenCastBtn)
        toolsCard.addView(sendFileBtn)
        toolsCard.addView(sendClipBtn)
        toolsCard.addView(notifAccessBtn)
        toolsCard.addView(permsBtn)
        toolsCard.addView(accessBtn)

        val footer = TextView(this).apply {
            text = "Made by Satyam Kumar • v2.1"
            textSize = 13f
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor("#38BDF8"))
            setPadding(0, 36, 0, 16)
        }

        rootLayout.addView(title)
        rootLayout.addView(subtitle)
        rootLayout.addView(statusText)
        rootLayout.addView(spacer(24))
        rootLayout.addView(inputCard)
        rootLayout.addView(spacer(24))
        rootLayout.addView(toolsCard)
        rootLayout.addView(footer)
        scroll.addView(rootLayout)
        setContentView(scroll)

        PhoneLinkClient.onStatusChanged = { status ->
            runOnUiThread { statusText.text = "Status: $status" }
        }

        startBonjourDiscovery()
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
            setPadding(24, 24, 24, 24)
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
            Manifest.permission.RECORD_AUDIO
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
