package com.phonelink.mac

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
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

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val scroll = ScrollView(this)
        val layout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(48, 64, 48, 48)
        }

        val title = TextView(this).apply {
            text = "Phone Link for Mac"
            textSize = 24f
        }
        statusText = TextView(this).apply {
            text = "Status: Disconnected"
            textSize = 15f
            setPadding(0, 16, 0, 24)
        }

        val prefs = getSharedPreferences("phone_link_ui", Context.MODE_PRIVATE)
        hostInput = EditText(this).apply {
            hint = "Mac IP (e.g. 192.168.1.42)"
            setText(prefs.getString("host", ""))
        }
        portInput = EditText(this).apply {
            hint = "Port (default 48721)"
            setText(prefs.getString("port", "48721"))
        }
        pinInput = EditText(this).apply {
            hint = "6-digit Pairing PIN"
            setText(prefs.getString("pin", ""))
        }

        val connectBtn = Button(this).apply {
            text = "Connect to Mac"
            setOnClickListener {
                val host = hostInput.text.toString().trim()
                val port = portInput.text.toString().trim().toIntOrNull() ?: 48721
                val pin = pinInput.text.toString().trim()
                if (host.isEmpty()) {
                    statusText.text = "Status: Enter your Mac's IP address first"
                    return@setOnClickListener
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
        }

        val disconnectBtn = Button(this).apply {
            text = "Disconnect"
            setOnClickListener {
                runCatching {
                    stopService(Intent(this@MainActivity, PhoneLinkForegroundService::class.java))
                }
            }
        }

        val notifAccessBtn = Button(this).apply {
            text = "1. Enable Notification Access"
            setOnClickListener {
                runCatching {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                }.onFailure {
                    statusText.text = "Status: Open Settings -> Notification Access manually"
                }
            }
        }

        val permsBtn = Button(this).apply {
            text = "2. Grant Phone, Contacts & SMS Permissions"
            setOnClickListener {
                requestNeededPermissions()
            }
        }

        layout.addView(title)
        layout.addView(statusText)
        layout.addView(hostInput)
        layout.addView(portInput)
        layout.addView(pinInput)
        layout.addView(connectBtn)
        layout.addView(disconnectBtn)
        layout.addView(notifAccessBtn)
        layout.addView(permsBtn)
        scroll.addView(layout)
        setContentView(scroll)

        PhoneLinkClient.onStatusChanged = { status ->
            runOnUiThread { statusText.text = "Status: $status" }
        }

        startBonjourDiscovery()
    }

    private fun requestNeededPermissions() {
        val perms = mutableListOf(
            Manifest.permission.READ_PHONE_STATE,
            Manifest.permission.READ_CALL_LOG,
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
        }
        val missing = perms.filter {
            ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) {
            statusText.text = "Status: All permissions granted"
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
            // Ignore NSD failures on devices with Wi-Fi disabled or restricted mDNS
        }
    }

    override fun onDestroy() {
        runCatching { discoveryListener?.let { nsdManager?.stopServiceDiscovery(it) } }
        super.onDestroy()
    }
}
