package com.phonelink.mac

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.util.Log
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.File
import java.io.FileOutputStream
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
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

                Socket().use { sock ->
                    sock.connect(InetSocketAddress(host, FILE_PORT), 5000)
                    val out = sock.getOutputStream()
                    out.write(header.toByteArray(Charsets.UTF_8))
                    file.inputStream().use { it.copyTo(out) }
                    out.flush()
                }
                onDone("Downloaded ${file.name} to Mac")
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

                Socket().use { sock ->
                    sock.connect(InetSocketAddress(host, FILE_PORT), 5000)
                    val out = sock.getOutputStream()
                    out.write(header.toByteArray(Charsets.UTF_8))
                    out.write(bytes)
                    out.flush()
                }
                onDone("Sent $fileName to Mac")
            } catch (e: Exception) {
                onDone("File send failed: ${e.message}")
            }
        }.start()
    }

    private fun handleIncomingFile(context: Context, sock: Socket) {
        try {
            sock.use { s ->
                val input = BufferedInputStream(s.getInputStream())
                val headerBytes = ArrayList<Byte>()
                while (true) {
                    val b = input.read()
                    if (b == -1 || b == '\n'.code) break
                    headerBytes.add(b.toByte())
                }
                val headerJson = JSONObject(String(headerBytes.toByteArray(), Charsets.UTF_8))
                val fileName = File(headerJson.optString("file_name", "received_file")).name
                val fileSize = headerJson.optLong("file_size", 0L)

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val values = ContentValues().apply {
                        put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                        put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/PhoneLink")
                    }
                    val uri = context.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    if (uri != null) {
                        context.contentResolver.openOutputStream(uri)?.use { out ->
                            copyBytes(input, out, fileSize)
                        }
                    }
                } else {
                    @Suppress("DEPRECATION")
                    val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "PhoneLink")
                    dir.mkdirs()
                    FileOutputStream(File(dir, fileName)).use { out ->
                        copyBytes(input, out, fileSize)
                    }
                }
                PhoneLinkClient.onStatusChanged?.invoke("Received file: $fileName")
            }
        } catch (e: Exception) {
            Log.e(TAG, "Receive file failed: ${e.message}")
        }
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
