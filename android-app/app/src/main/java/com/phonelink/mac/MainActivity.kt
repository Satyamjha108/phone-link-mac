package com.phonelink.mac

import android.Manifest
import android.content.Context
import android.content.Intent
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.ActivityCompat

class MainActivity : AppCompatActivity() {

    private lateinit var statusText: TextView
    private lateinit var hostInput: EditText
    private lateinit var portInput: EditText
    private lateinit var pinInput: EditText

    private var nsdManager: NsdManager? = null
    private var discoveryListener: NsdManager.DiscoveryListener? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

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
                prefs.edit().putString("host", host).putString("port", "$port").putString("pin", pin).apply()

                val svcIntent = Intent(this@MainActivity, PhoneLinkForegroundService::class.java).apply {
                    putExtra(PhoneLinkForegroundService.EXTRA_HOST, host)
                    putExtra(PhoneLinkForegroundService.EXTRA_PORT, port)
                    putExtra(PhoneLinkForegroundService.EXTRA_PIN, pin)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    startForegroundService(svcIntent)
                } else {
                    startService(svcIntent)
                }
            }
        }

        val disconnectBtn = Button(this).apply {
            text = "Disconnect"
            setOnClickListener {
                stopService(Intent(this@MainActivity, PhoneLinkForegroundService::class.java))
            }
        }

        val notifAccessBtn = Button(this).apply {
            text = "1. Enable Notification Access"
            setOnClickListener {
                startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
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
        setContentView(layout)

        PhoneLinkClient.onStatusChanged = { status ->
            runOnUiThread { statusText.text = "Status: $status" }
        }

        startBonjourDiscovery()
    }

    private fun requestNeededPermissions() {
        val perms = mutableListOf(
            Manifest.permission.READ_PHONE_STATE,
            Manifest.permission.READ_CALL_LOG,
            Manifest.permission.ANSWER_PHONE_CALLS,
            Manifest.permission.READ_CONTACTS,
            Manifest.permission.READ_SMS,
            Manifest.permission.SEND_SMS,
            Manifest.permission.RECEIVE_SMS,
            Manifest.permission.RECORD_AUDIO
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            perms.add(Manifest.permission.BLUETOOTH_CONNECT)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            perms.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        ActivityCompat.requestPermissions(this, perms.toTypedArray(), 101)
    }

    private fun startBonjourDiscovery() {
        nsdManager = getSystemService(Context.NSD_SERVICE) as NsdManager
        discoveryListener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(regType: String) {}
            override fun onServiceFound(service: NsdServiceInfo) {
                if (service.serviceType.contains("_phonelink._tcp")) {
                    @Suppress("DEPRECATION")
                    nsdManager?.resolveService(service, object : NsdManager.ResolveListener {
                        override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {}
                        override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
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
            override fun onServiceLost(service: NsdServiceInfo) {}
            override fun onDiscoveryStopped(serviceType: String) {}
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {}
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}
        }
        nsdManager?.discoverServices("_phonelink._tcp.", NsdManager.PROTOCOL_DNS_SD, discoveryListener)
    }

    override fun onDestroy() {
        runCatching { discoveryListener?.let { nsdManager?.stopServiceDiscovery(it) } }
        super.onDestroy()
    }
}
