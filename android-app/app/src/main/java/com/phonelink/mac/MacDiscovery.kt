package com.phonelink.mac

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.util.Log

/**
 * Automatic mDNS / Bonjour discovery for Phone Link for Mac (`_phonelink._tcp`).
 * Keeps `lastHost` and `lastPort` fresh even when the Mac wakes from sleep or changes Wi-Fi IP,
 * so the Android companion reconnects silently with zero user interaction.
 */
object MacDiscovery {
    private const val TAG = "MacDiscovery"
    private const val SERVICE_TYPE = "_phonelink._tcp."

    @Volatile var lastHost: String? = null
        private set
    @Volatile var lastPort: Int? = null
        private set

    private var nsdManager: NsdManager? = null
    private var discoveryListener: NsdManager.DiscoveryListener? = null
    @Volatile private var running = false

    fun start(context: Context, onDiscovered: ((String, Int) -> Unit)? = null) {
        if (running) return
        val appContext = context.applicationContext
        val manager = appContext.getSystemService(Context.NSD_SERVICE) as? NsdManager ?: return
        nsdManager = manager
        running = true

        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(regType: String) {
                Log.d(TAG, "Bonjour discovery started for $regType")
            }

            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                if (!serviceInfo.serviceType.contains("_phonelink")) return
                runCatching {
                    @Suppress("DEPRECATION")
                    manager.resolveService(serviceInfo, object : NsdManager.ResolveListener {
                        override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) {
                            Log.w(TAG, "Resolve failed ($errorCode) for ${info.serviceName}")
                        }

                        override fun onServiceResolved(info: NsdServiceInfo) {
                            val hostAddr = info.host?.hostAddress ?: return
                            val port = info.port
                            if (hostAddr.isNotEmpty() && port > 0) {
                                lastHost = hostAddr
                                lastPort = port
                                Log.i(TAG, "Discovered Mac at $hostAddr:$port")
                                onDiscovered?.invoke(hostAddr, port)
                            }
                        }
                    })
                }
            }

            override fun onServiceLost(serviceInfo: NsdServiceInfo) {
                Log.d(TAG, "Service lost: ${serviceInfo.serviceName}")
            }

            override fun onDiscoveryStopped(serviceType: String) {
                running = false
            }

            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                Log.w(TAG, "Start discovery failed: $errorCode")
                running = false
            }

            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {
                Log.w(TAG, "Stop discovery failed: $errorCode")
                running = false
            }
        }
        discoveryListener = listener

        runCatching {
            manager.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, listener)
        }.onFailure {
            Log.w(TAG, "discoverServices failed: ${it.message}")
            running = false
        }
    }

    fun stop() {
        running = false
        val listener = discoveryListener
        discoveryListener = null
        if (listener != null) {
            runCatching { nsdManager?.stopServiceDiscovery(listener) }
        }
    }
}
