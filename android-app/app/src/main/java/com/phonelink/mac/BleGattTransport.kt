package com.phonelink.mac

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.ParcelUuid
import android.util.Log
import androidx.core.content.ContextCompat
import java.io.ByteArrayOutputStream
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

object BleGattTransport {
    private const val TAG = "BleGattTransport"
    val SERVICE_UUID: UUID = UUID.fromString("8CE255C0-200A-11E0-AC64-0800200C9A66")
    val RX_CHAR_UUID: UUID = UUID.fromString("8CE255C1-200A-11E0-AC64-0800200C9A66")
    val TX_CHAR_UUID: UUID = UUID.fromString("8CE255C2-200A-11E0-AC64-0800200C9A66")
    private val CCCD_UUID: UUID = UUID.fromString("00002902-0000-1000-8000-00805F9B34FB")

    private var activeGatt: BluetoothGatt? = null
    private var rxChar: BluetoothGattCharacteristic? = null
    private val connected = AtomicBoolean(false)
    private var negotiatedMtu = 180
    private val writeSemaphore = Semaphore(1)
    private val sendLock = Any()

    fun isConnected(): Boolean = connected.get()

    fun hasBlePermissions(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_SCAN) == PackageManager.PERMISSION_GRANTED &&
                ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
        } else {
            ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        }
    }

    @SuppressLint("MissingPermission")
    fun connectAndRun(
        context: Context,
        runningFlag: AtomicBoolean,
        onStatus: (String) -> Unit,
        onConnectedReady: (String) -> Unit,
        onLineReceived: (String) -> Unit
    ): Boolean {
        if (PhoneLinkClient.isWireGuardOrTunnelActive(context)) {
            Log.i(TAG, "WireGuard/VPN tunnel active — skipping Bluetooth LE fallback.")
            return false
        }
        if (!hasBlePermissions(context)) {
            onStatus("Grant Bluetooth Scan & Connect permissions")
            return false
        }
        val mgr = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val adapter: BluetoothAdapter? = mgr?.adapter
        if (adapter == null || !adapter.isEnabled) {
            if (PhoneLinkClient.isWireGuardOrTunnelActive(context)) {
                Log.i(TAG, "WireGuard/Azure tunnel host found, skipping Bluetooth-on requirement.")
                return false
            }
            onStatus("Turn on Bluetooth on your phone")
            return false
        }
        val scanner = adapter.bluetoothLeScanner ?: return false

        onStatus("Scanning for Mac via Bluetooth LE...")
        val scanLatch = CountDownLatch(1)
        var foundDevice: BluetoothDevice? = null

        val scanCallback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) {
                if (foundDevice == null) {
                    foundDevice = result.device
                    runCatching { scanner.stopScan(this) }
                    scanLatch.countDown()
                }
            }

            override fun onScanFailed(errorCode: Int) {
                Log.w(TAG, "BLE scan failed: $errorCode")
                scanLatch.countDown()
            }
        }

        val filters = listOf(ScanFilter.Builder().setServiceUuid(ParcelUuid(SERVICE_UUID)).build())
        val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
        runCatching { scanner.startScan(filters, settings, scanCallback) }.onFailure {
            Log.w(TAG, "startScan failed: ${it.message}")
            return false
        }

        scanLatch.await(7, TimeUnit.SECONDS)
        runCatching { scanner.stopScan(scanCallback) }

        val target = foundDevice ?: return false
        val deviceName = target.name ?: "Mac (BLE)"
        onStatus("Linking Bluetooth LE to $deviceName...")

        val readyLatch = CountDownLatch(1)
        val disconnectLatch = CountDownLatch(1)
        val rxBuffer = ByteArrayOutputStream()
        var setupOk = false

        val gattCallback = object : BluetoothGattCallback() {
            override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
                if (newState == BluetoothProfile.STATE_CONNECTED) {
                    negotiatedMtu = 180
                    if (!gatt.requestMtu(512)) {
                        gatt.discoverServices()
                    }
                } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                    connected.set(false)
                    readyLatch.countDown()
                    disconnectLatch.countDown()
                }
            }

            override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
                if (status == BluetoothGatt.GATT_SUCCESS) {
                    negotiatedMtu = (mtu - 3).coerceIn(20, 240)
                }
                gatt.discoverServices()
            }

            override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
                val svc = gatt.getService(SERVICE_UUID)
                val rx = svc?.getCharacteristic(RX_CHAR_UUID)
                val tx = svc?.getCharacteristic(TX_CHAR_UUID)
                if (svc == null || rx == null || tx == null) {
                    readyLatch.countDown()
                    return
                }
                rxChar = rx
                gatt.setCharacteristicNotification(tx, true)
                val desc = tx.getDescriptor(CCCD_UUID)
                if (desc != null) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        gatt.writeDescriptor(desc, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
                    } else {
                        @Suppress("DEPRECATION")
                        desc.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                        @Suppress("DEPRECATION")
                        gatt.writeDescriptor(desc)
                    }
                } else {
                    setupOk = true
                    connected.set(true)
                    readyLatch.countDown()
                }
            }

            override fun onDescriptorWrite(gatt: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
                gatt.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_HIGH)
                setupOk = (status == BluetoothGatt.GATT_SUCCESS)
                connected.set(setupOk)
                readyLatch.countDown()
            }

            override fun onCharacteristicWrite(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic, status: Int) {
                writeSemaphore.release()
            }

            override fun onCharacteristicChanged(
                gatt: BluetoothGatt,
                characteristic: BluetoothGattCharacteristic,
                value: ByteArray
            ) {
                handleIncomingBytes(value, rxBuffer, onLineReceived)
            }

            @Deprecated("Deprecated in API 33")
            override fun onCharacteristicChanged(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic) {
                @Suppress("DEPRECATION")
                val value = characteristic.value ?: return
                handleIncomingBytes(value, rxBuffer, onLineReceived)
            }
        }

        activeGatt = target.connectGatt(context, false, gattCallback, BluetoothDevice.TRANSPORT_LE)
        readyLatch.await(10, TimeUnit.SECONDS)

        if (!setupOk || !connected.get()) {
            close()
            return false
        }

        onConnectedReady(deviceName)
        while (runningFlag.get() && connected.get()) {
            if (disconnectLatch.await(500, TimeUnit.MILLISECONDS)) break
        }
        close()
        return true
    }

    private fun handleIncomingBytes(
        bytes: ByteArray,
        buffer: ByteArrayOutputStream,
        onLineReceived: (String) -> Unit
    ) {
        synchronized(buffer) {
            buffer.write(bytes)
            val data = buffer.toByteArray()
            var start = 0
            for (i in data.indices) {
                if (data[i] == '\n'.code.toByte()) {
                    val line = String(data, start, i - start, Charsets.UTF_8).trim()
                    if (line.isNotEmpty()) onLineReceived(line)
                    start = i + 1
                }
            }
            if (start > 0) {
                buffer.reset()
                if (start < data.size) {
                    buffer.write(data, start, data.size - start)
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    fun sendLine(json: String) {
        synchronized(sendLock) {
            val gatt = activeGatt ?: return
            val rx = rxChar ?: return
            if (!connected.get()) return

            val bytes = (json + "\n").toByteArray(Charsets.UTF_8)
            var offset = 0
            var failed = false
            while (offset < bytes.size && connected.get()) {
                val end = (offset + negotiatedMtu).coerceAtMost(bytes.size)
                val chunk = bytes.copyOfRange(offset, end)
                if (!writeSemaphore.tryAcquire(4, TimeUnit.SECONDS)) {
                    Log.w(TAG, "BLE write semaphore timeout at $offset/${bytes.size}")
                    failed = true
                    break
                }
                val ok = writeChunkCompat(gatt, rx, chunk)
                if (!ok) {
                    writeSemaphore.release()
                    failed = true
                    break
                }
                offset = end
            }
            if (failed && connected.get() && writeSemaphore.tryAcquire(1, TimeUnit.SECONDS)) {
                // Flush newline so the Mac receiver discards the partial JSON line instead of poisoning future messages.
                if (!writeChunkCompat(gatt, rx, byteArrayOf('\n'.code.toByte()))) {
                    writeSemaphore.release()
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun writeChunkCompat(gatt: BluetoothGatt, rx: BluetoothGattCharacteristic, chunk: ByteArray): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            gatt.writeCharacteristic(rx, chunk, BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT) == BluetoothStatusCodes.SUCCESS
        } else {
            @Suppress("DEPRECATION")
            rx.value = chunk
            rx.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
            @Suppress("DEPRECATION")
            gatt.writeCharacteristic(rx)
        }
    }

    @SuppressLint("MissingPermission")
    fun close() {
        connected.set(false)
        runCatching { activeGatt?.disconnect() }
        runCatching { activeGatt?.close() }
        activeGatt = null
        rxChar = null
        writeSemaphore.drainPermits()
        writeSemaphore.release()
    }
}
