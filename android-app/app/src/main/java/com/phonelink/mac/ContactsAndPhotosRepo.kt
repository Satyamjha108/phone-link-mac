package com.phonelink.mac

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.provider.ContactsContract
import android.provider.MediaStore
import android.util.Base64
import org.json.JSONObject
import java.io.ByteArrayOutputStream

object ContactsAndPhotosRepo {

    fun readContacts(context: Context, limit: Int = 500): List<Triple<String, String, String>> {
        val result = mutableListOf<Triple<String, String, String>>()
        val seen = HashSet<String>()
        try {
            context.contentResolver.query(
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                arrayOf(
                    ContactsContract.CommonDataKinds.Phone._ID,
                    ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                    ContactsContract.CommonDataKinds.Phone.NUMBER
                ),
                null,
                null,
                "${ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME} ASC"
            )?.use { c ->
                val idIdx = c.getColumnIndexOrThrow(ContactsContract.CommonDataKinds.Phone._ID)
                val nameIdx = c.getColumnIndexOrThrow(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
                val numIdx = c.getColumnIndexOrThrow(ContactsContract.CommonDataKinds.Phone.NUMBER)
                while (c.moveToNext() && result.size < limit) {
                    val id = c.getString(idIdx).orEmpty()
                    val name = c.getString(nameIdx).orEmpty().trim()
                    val num = c.getString(numIdx).orEmpty().trim()
                    if (name.isEmpty() || num.isEmpty()) continue
                    val dedupKey = "$name|$num"
                    if (seen.add(dedupKey)) {
                        result.add(Triple(id, name, num))
                    }
                }
            }
        } catch (_: SecurityException) {
        }
        return result
    }

    fun readRecentPhotos(context: Context, limit: Int = 36, compactForBle: Boolean = false): List<JSONObject> {
        val list = mutableListOf<JSONObject>()
        try {
            context.contentResolver.query(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                arrayOf(
                    MediaStore.Images.Media._ID,
                    MediaStore.Images.Media.DISPLAY_NAME,
                    MediaStore.Images.Media.DATE_ADDED
                ),
                null,
                null,
                "${MediaStore.Images.Media.DATE_ADDED} DESC"
            )?.use { c ->
                val idIdx = c.getColumnIndexOrThrow(MediaStore.Images.Media._ID)
                val nameIdx = c.getColumnIndexOrThrow(MediaStore.Images.Media.DISPLAY_NAME)
                val dateIdx = c.getColumnIndexOrThrow(MediaStore.Images.Media.DATE_ADDED)
                while (c.moveToNext() && list.size < limit) {
                    val id = c.getLong(idIdx)
                    val name = c.getString(nameIdx) ?: "photo_$id.jpg"
                    val dateMs = c.getLong(dateIdx) * 1000L
                    val thumbB64 = loadThumbnailBase64(context, id, compactForBle) ?: continue
                    list.add(JSONObject().apply {
                        put("id", id.toString())
                        put("display_name", name)
                        put("date_ms", dateMs)
                        put("thumbnail_base64", thumbB64)
                    })
                }
            }
        } catch (_: Exception) {
        }
        return list
    }

    private fun loadThumbnailBase64(context: Context, id: Long, compactForBle: Boolean = false): String? {
        return runCatching {
            val uri = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id)
            val size = if (compactForBle) 112 else 240
            val quality = if (compactForBle) 48 else 70
            val bmp: Bitmap? = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
                context.contentResolver.loadThumbnail(uri, android.util.Size(size, size), null)
            } else {
                @Suppress("DEPRECATION")
                MediaStore.Images.Thumbnails.getThumbnail(context.contentResolver, id, MediaStore.Images.Thumbnails.MINI_KIND, null)
            }
            bmp?.let {
                val out = ByteArrayOutputStream()
                it.compress(Bitmap.CompressFormat.JPEG, quality, out)
                it.recycle()
                Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
            }
        }.getOrNull()
    }

    fun readFullPhoto(context: Context, photoIdStr: String): Pair<String, String>? {
        val id = photoIdStr.toLongOrNull() ?: return null
        return runCatching {
            val uri = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id)
            var displayName = "photo_$id.jpg"
            context.contentResolver.query(uri, arrayOf(MediaStore.Images.Media.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) displayName = it.getString(0) ?: displayName
            }
            val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return null
            // If very large (> 6MB), re-encode at 92% JPEG to keep transfer snappy
            val finalBytes = if (bytes.size > 6 * 1024 * 1024) {
                val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                val out = ByteArrayOutputStream()
                bmp.compress(Bitmap.CompressFormat.JPEG, 92, out)
                bmp.recycle()
                out.toByteArray()
            } else {
                bytes
            }
            Pair(displayName, Base64.encodeToString(finalBytes, Base64.NO_WRAP))
        }.getOrNull()
    }
}
