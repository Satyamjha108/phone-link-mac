package com.phonelink.mac

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.util.Base64
import android.util.Log
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.File
import java.io.FileOutputStream
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean

object FileTransferClient {
    private const val TAG = "FileTransferClient"
    private const val FILE_PORT = 48723

    private val running = AtomicBoolean(false)
    private var serverSocket: ServerSocket? = null

    fun startReceiver(context: Context) {
        if (running.getAndSet(true)) return
        val appContext = context.applicationContext
        Thread {
            try {
                val srv = ServerSocket(FILE_PORT)
                serverSocket = srv
                while (running.get()) {
                    val client = runCatching { srv.accept() }.getOrNull() ?: break
                    Thread { handleIncomingFile(appContext, client) }.start()
                }
            } catch (e: Exception) {
                Log.w(TAG, "File receiver stopped: ${e.message}")
            }
        }.start()
    }

    fun stopReceiver() {
        running.set(false)
        runCatching { serverSocket?.close() }
        serverSocket = null
    }

    fun sendLocalFileToMac(host: String, localPath: String, onDone: (String) -> Unit) {
        Thread {
            try {
                val file = File(localPath)
                if (!file.exists() || !file.isFile) throw IllegalStateException("File not found")
                val header = JSONObject().apply {
                    put("direction", "push")
                    put("file_name", file.name)
                    put("file_size", file.length())
                }.toString() + "\n"

                val sentTcp = if (host.isNotEmpty()) {
                    runCatching {
                        Socket().use { sock ->
                            sock.connect(InetSocketAddress(host, FILE_PORT), 1500)
                            val out = sock.getOutputStream()
                            val fileKey = PhoneLinkClient.sessionKeys?.files
                            if (fileKey != null) {
                                val ch = SecureChannelV2(fileKey, isServer = false)
                                out.write(ch.sealFrame(header.toByteArray(Charsets.UTF_8)))
                                file.inputStream().use { inp ->
                                    val buf = ByteArray(65536)
                                    while (true) {
                                        val n = inp.read(buf)
                                        if (n <= 0) break
                                        out.write(ch.sealFrame(buf.copyOf(n)))
                                    }
                                }
                            } else {
                                out.write(header.toByteArray(Charsets.UTF_8))
                                file.inputStream().use { it.copyTo(out) }
                            }
                            out.flush()
                        }
                        true
                    }.getOrDefault(false)
                } else {
                    false
                }

                if (sentTcp) {
                    onDone("Downloaded ${file.name} to Mac")
                } else if (PhoneLinkClient.isConnected()) {
                    sendBytesOverBluetooth(file.name, file.readBytes(), onDone)
                } else {
                    onDone("Download failed: Mac unreachable")
                }
            } catch (e: Exception) {
                onDone("Download failed: ${e.message}")
            }
        }.start()
    }

    fun sendFileToMac(context: Context, host: String, uri: Uri, onDone: (String) -> Unit) {
        Thread {
            try {
                val resolver = context.contentResolver
                var fileName = "file_${System.currentTimeMillis()}"
                var fileSize = 0L
                resolver.query(uri, null, null, null, null)?.use { c ->
                    val nameIdx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val sizeIdx = c.getColumnIndex(OpenableColumns.SIZE)
                    if (c.moveToFirst()) {
                        if (nameIdx >= 0) fileName = c.getString(nameIdx) ?: fileName
                        if (sizeIdx >= 0) fileSize = c.getLong(sizeIdx)
                    }
                }
                val bytes = resolver.openInputStream(uri)?.use { it.readBytes() }
                    ?: throw IllegalStateException("Cannot read file")
                if (fileSize <= 0) fileSize = bytes.size.toLong()

                val header = JSONObject().apply {
                    put("direction", "push")
                    put("file_name", fileName)
                    put("file_size", fileSize)
                }.toString() + "\n"

                val sentTcp = if (host.isNotEmpty()) {
                    runCatching {
                        Socket().use { sock ->
                            sock.connect(InetSocketAddress(host, FILE_PORT), 1500)
                            val out = sock.getOutputStream()
                            val fileKey = PhoneLinkClient.sessionKeys?.files
                            if (fileKey != null) {
                                val ch = SecureChannelV2(fileKey, isServer = false)
                                out.write(ch.sealFrame(header.toByteArray(Charsets.UTF_8)))
                                var offset = 0
                                while (offset < bytes.size) {
                                    val end = minOf(offset + 65536, bytes.size)
                                    out.write(ch.sealFrame(bytes.copyOfRange(offset, end)))
                                    offset = end
                                }
                            } else {
                                out.write(header.toByteArray(Charsets.UTF_8))
                                out.write(bytes)
                            }
                            out.flush()
                        }
                        true
                    }.getOrDefault(false)
                } else {
                    false
                }

                if (sentTcp) {
                    onDone("Sent $fileName to Mac")
                } else if (PhoneLinkClient.isConnected()) {
                    sendBytesOverBluetooth(fileName, bytes, onDone)
                } else {
                    onDone("File send failed: Mac unreachable")
                }
            } catch (e: Exception) {
                onDone("File send failed: ${e.message}")
            }
        }.start()
    }

    private fun sendBytesOverBluetooth(fileName: String, bytes: ByteArray, onDone: (String) -> Unit) {
        val isBle = BleGattTransport.isConnected()
        val chunkSize = if (isBle) 4 * 1024 else 24 * 1024
        val total = maxOf(1, (bytes.size + chunkSize - 1) / chunkSize)
        val tid = UUID.randomUUID().toString()
        for (idx in 0 until total) {
            val start = idx * chunkSize
            val end = minOf(start + chunkSize, bytes.size)
            val slice = bytes.copyOfRange(start, end)
            val b64 = Base64.encodeToString(slice, Base64.NO_WRAP)
            PhoneLinkClient.sendJsonLine(
                Protocol.btFileChunk(tid, fileName, bytes.size.toLong(), idx, total, b64)
            )
            Thread.sleep(if (isBle) 40 else 15)
        }
        onDone("Sent $fileName via Bluetooth")
    }

    fun saveIncomingBytes(context: Context, fileName: String, bytes: ByteArray) {
        runCatching {
            val safeName = File(fileName).name
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                    put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/PhoneLink")
                }
                val uri = context.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                if (uri != null) {
                    context.contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                }
            } else {
                @Suppress("DEPRECATION")
                val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "PhoneLink")
                dir.mkdirs()
                FileOutputStream(File(dir, safeName)).use { it.write(bytes) }
            }
            PhoneLinkClient.onStatusChanged?.invoke("Received file (BT): $safeName")
        }
    }

    private fun handleIncomingFile(context: Context, sock: Socket) {
        try {
            sock.use { s ->
                val input = BufferedInputStream(s.getInputStream())
                val fileKey = PhoneLinkClient.sessionKeys?.files
                val ch = fileKey?.let { SecureChannelV2(it, isServer = false) }
                val headerJson = if (ch != null) {
                    val hdrFrame = SecureChannelV2.readFrame(input) ?: return
                    JSONObject(String(ch.openFrame(hdrFrame), Charsets.UTF_8))
                } else {
                    val headerBytes = ArrayList<Byte>()
                    while (true) {
                        val b = input.read()
                        if (b == -1 || b == '\n'.code) break
                        headerBytes.add(b.toByte())
                    }
                    JSONObject(String(headerBytes.toByteArray(), Charsets.UTF_8))
                }
                val fileName = File(headerJson.optString("file_name", "received_file")).name
                val fileSize = headerJson.optLong("file_size", 0L)

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val values = ContentValues().apply {
                        put(MediaStore.Downloads.DISPLAY_NAME, safeNameOrDefault(fileName))
                        put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/PhoneLink")
                    }
                    val uri = context.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    if (uri != null) {
                        context.contentResolver.openOutputStream(uri)?.use { out ->
                            if (ch != null) copyEncryptedBytes(input, out, ch, fileSize) else copyBytes(input, out, fileSize)
                        }
                    }
                } else {
                    @Suppress("DEPRECATION")
                    val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "PhoneLink")
                    dir.mkdirs()
                    FileOutputStream(File(dir, fileName)).use { out ->
                        if (ch != null) copyEncryptedBytes(input, out, ch, fileSize) else copyBytes(input, out, fileSize)
                    }
                }
                PhoneLinkClient.onStatusChanged?.invoke("Received file: $fileName")
            }
        } catch (e: Exception) {
            Log.e(TAG, "Receive file failed: ${e.message}")
        }
    }

    private fun safeNameOrDefault(name: String): String = name.ifBlank { "received_file" }

    private fun copyEncryptedBytes(
        input: BufferedInputStream,
        out: java.io.OutputStream,
        ch: SecureChannelV2,
        expected: Long
    ) {
        var total = 0L
        while (expected <= 0 || total < expected) {
            val frame = SecureChannelV2.readFrame(input) ?: break
            val plain = ch.openFrame(frame)
            out.write(plain)
            total += plain.size
        }
        out.flush()
    }

    private fun copyBytes(input: BufferedInputStream, out: java.io.OutputStream, expected: Long) {
        val buf = ByteArray(16384)
        var total = 0L
        while (expected <= 0 || total < expected) {
            val read = input.read(buf)
            if (read <= 0) break
            out.write(buf, 0, read)
            total += read
        }
        out.flush()
    }
}
