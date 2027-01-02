package com.phonelink.mac

import android.os.Environment
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

object FileExplorerRepo {

    fun listDirectory(requestedPath: String, maxEntries: Int = 300): JSONObject {
        val rootDir = Environment.getExternalStorageDirectory()
        val target = if (requestedPath.isBlank()) rootDir else File(requestedPath)
        val safeDir = if (target.exists() && target.isDirectory) target else rootDir

        val entriesArr = JSONArray()
        var children = runCatching { safeDir.listFiles()?.toList() }.getOrNull().orEmpty()
            .filter { !it.name.startsWith(".") }
            .sortedWith(compareByDescending<File> { it.isDirectory }.thenBy(String.CASE_INSENSITIVE_ORDER) { it.name })

        // Fallback for Android 13-17 / HyperOS when root listFiles() is restricted without MANAGE_EXTERNAL_STORAGE.
        if (children.isEmpty() && safeDir.absolutePath == rootDir.absolutePath) {
            val stdDirs = listOf("Download", "DCIM", "Pictures", "Documents", "Music", "Movies")
                .map { File(rootDir, it) }
                .filter { it.exists() && it.isDirectory }
            if (stdDirs.isNotEmpty()) {
                children = stdDirs
            }
        }

        for (file in children.take(maxEntries)) {
            entriesArr.put(JSONObject().apply {
                put("name", file.name)
                put("path", file.absolutePath)
                put("is_dir", file.isDirectory)
                put("size", if (file.isFile) file.length() else 0L)
                put("modified_ms", file.lastModified())
            })
        }

        val parentPath = if (safeDir.absolutePath == rootDir.absolutePath) {
            null
        } else {
            safeDir.parentFile?.absolutePath
        }

        return JSONObject().apply {
            put("path", safeDir.absolutePath)
            if (parentPath != null) put("parent_path", parentPath)
            put("entries", entriesArr)
        }
    }
}
