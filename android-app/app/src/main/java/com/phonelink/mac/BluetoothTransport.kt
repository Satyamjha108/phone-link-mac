package com.phonelink.mac

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import java.io.BufferedReader
import java.io.BufferedWriter
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.util.UUID

object BluetoothTransport {
    private const val TAG = "BluetoothTransport"
    private const val PREFS = "phone_link_prefs"
    private const val KEY_BT_MAC = "bt_mac_address"

    val SERVICE_UUID: UUID = UUID.fromString("8ce255c0-200a-11e0-ac64-0800200c9a66")
    val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")

    private var socket: BluetoothSocket? = null
    private var writer: BufferedWriter? = null

    fun hasBluetoothPermission(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    @SuppressLint("MissingPermission")
    fun getPairedDevices(context: Context): List<BluetoothDevice> {
        if (!hasBluetoothPermission(context)) return emptyList()
        return runCatching {
            val mgr = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            val adapter: BluetoothAdapter? = mgr?.adapter
            adapter?.bondedDevices?.toList().orEmpty()
                .sortedByDescending { it.bluetoothClass?.majorDeviceClass == BluetoothClass.Device.Major.COMPUTER }
        }.getOrDefault(emptyList())
    }

    @SuppressLint("MissingPermission")
    fun connectToPairedMac(
        context: Context,
        preferredAddress: String?,
        onStatus: ((String) -> Unit)? = null,
        onConnected: (BufferedReader, BufferedWriter, String) -> Unit
    ): Boolean {
        if (PhoneLinkClient.isWireGuardOrTunnelActive(context)) {
            onStatus?.invoke("WireGuard/VPN active — using TCP instead of Bluetooth")
            return false
        }
        if (!hasBluetoothPermission(context)) {
            onStatus?.invoke("Grant Bluetooth permission (Step 2)")
            return false
        }
        val mgr = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val adapter: BluetoothAdapter? = mgr?.adapter
        if (adapter == null || !adapter.isEnabled) {
            onStatus?.invoke("Turn on Bluetooth on your phone")
            return false
        }

        val devices = getPairedDevices(context)
        if (devices.isEmpty()) {
            onStatus?.invoke("No paired Mac found — pair in Bluetooth Settings")
            return false
        }

        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val savedAddr = preferredAddress?.takeIf { it.isNotEmpty() } ?: prefs.getString(KEY_BT_MAC, null)

        val candidates: List<BluetoothDevice> = when {
            !savedAddr.isNullOrEmpty() -> {
                val exact = devices.filter { it.address == savedAddr }
                val computers = devices.filter {
                    it.address != savedAddr && it.bluetoothClass?.majorDeviceClass == BluetoothClass.Device.Major.COMPUTER
                }
                (exact + computers).ifEmpty { devices }
            }
            else -> {
                val computers = devices.filter {
                    it.bluetoothClass?.majorDeviceClass == BluetoothClass.Device.Major.COMPUTER
                }
                computers.ifEmpty { devices }
            }
        }

        runCatching { adapter.cancelDiscovery() }
        var lastError = "No Mac Bluetooth listener found"

        for (device in candidates) {
            val name = device.name ?: device.address ?: "Mac"
            onStatus?.invoke("Connecting Bluetooth to $name...")

            val attempts: List<Pair<String, () -> BluetoothSocket>> = listOf(
                "SDP" to { device.createRfcommSocketToServiceRecord(SERVICE_UUID) },
                "InsecureSDP" to { device.createInsecureRfcommSocketToServiceRecord(SERVICE_UUID) },
                "SPP" to { device.createRfcommSocketToServiceRecord(SPP_UUID) },
                "InsecureSPP" to { device.createInsecureRfcommSocketToServiceRecord(SPP_UUID) },
                "RFCOMM-Ch1" to {
                    @Suppress("UNCHECKED_CAST")
                    device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
                        .invoke(device, 1) as BluetoothSocket
                },
                "RFCOMM-Ch2" to {
                    @Suppress("UNCHECKED_CAST")
                    device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
                        .invoke(device, 2) as BluetoothSocket
                },
                "RFCOMM-Ch3" to {
                    @Suppress("UNCHECKED_CAST")
                    device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
                        .invoke(device, 3) as BluetoothSocket
                },
                "RFCOMM-Ch4" to {
                    @Suppress("UNCHECKED_CAST")
                    device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
                        .invoke(device, 4) as BluetoothSocket
                }
            )

            for ((mode, factory) in attempts) {
                try {
                    val sock = factory()
                    sock.connect()
                    socket = sock
                    prefs.edit().putString(KEY_BT_MAC, device.address).apply()
                    val r = BufferedReader(InputStreamReader(sock.inputStream, Charsets.UTF_8))
                    val w = BufferedWriter(OutputStreamWriter(sock.outputStream, Charsets.UTF_8))
                    writer = w
                    onConnected(r, w, name)
                    return true
                } catch (e: Exception) {
                    lastError = "${e.message ?: mode}"
                    Log.d(TAG, "BT [$mode] failed for $name: $lastError")
                    runCatching { socket?.close() }
                    socket = null
                }
            }
        }
        onStatus?.invoke("Bluetooth failed: $lastError")
        return false
    }

    fun close() {
        runCatching { writer?.close() }
        runCatching { socket?.close() }
        writer = null
        socket = null
    }
}
