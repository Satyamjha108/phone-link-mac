package com.phonelink.mac

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.util.Log
import java.io.BufferedReader
import java.io.BufferedWriter
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.util.UUID

object BluetoothTransport {
    private const val TAG = "BluetoothTransport"
    val SERVICE_UUID: UUID = UUID.fromString("8ce255c0-200a-11e0-ac64-0800200c9a66")

    private var socket: BluetoothSocket? = null
    private var writer: BufferedWriter? = null

    @SuppressLint("MissingPermission")
    fun getPairedDevices(context: Context): List<BluetoothDevice> {
        return runCatching {
            val mgr = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            val adapter: BluetoothAdapter? = mgr?.adapter
            adapter?.bondedDevices?.toList().orEmpty()
        }.getOrDefault(emptyList())
    }

    @SuppressLint("MissingPermission")
    fun connectToPairedMac(
        context: Context,
        preferredAddress: String?,
        onConnected: (BufferedReader, BufferedWriter, String) -> Unit
    ): Boolean {
        val devices = getPairedDevices(context)
        if (devices.isEmpty()) return false

        val ordered = if (!preferredAddress.isNullOrEmpty()) {
            devices.sortedByDescending { it.address == preferredAddress }
        } else {
            devices
        }

        for (device in ordered) {
            try {
                val sock = device.createRfcommSocketToServiceRecord(SERVICE_UUID)
                sock.connect()
                socket = sock
                val r = BufferedReader(InputStreamReader(sock.inputStream, Charsets.UTF_8))
                val w = BufferedWriter(OutputStreamWriter(sock.outputStream, Charsets.UTF_8))
                writer = w
                onConnected(r, w, device.name ?: "Mac (Bluetooth)")
                return true
            } catch (e: Exception) {
                Log.d(TAG, "BT connect skipped for ${device.name}: ${e.message}")
                runCatching { socket?.close() }
                socket = null
            }
        }
        return false
    }

    fun close() {
        runCatching { writer?.close() }
        runCatching { socket?.close() }
        writer = null
        socket = null
    }
}
