package com.phonelink.mac

import org.json.JSONArray
import org.json.JSONObject

data class SmsRecord(
    val id: String,
    val threadId: String,
    val phoneNumber: String,
    val contactName: String?,
    val body: String,
    val dateMs: Long,
    val isOutgoing: Boolean
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("thread_id", threadId)
        put("phone_number", phoneNumber)
        if (!contactName.isNullOrEmpty()) put("contact_name", contactName)
        put("body", body)
        put("date_ms", dateMs)
        put("is_outgoing", isOutgoing)
    }
}

object Protocol {
    fun envelope(type: String, payload: JSONObject): String {
        return JSONObject().apply {
            put("type", type)
            put("timestamp", System.currentTimeMillis())
            put("payload", payload)
        }.toString()
    }

    fun pairRequest(
        deviceName: String,
        deviceId: String,
        pin: String,
        token: String?,
        protocolVersion: Int? = null,
        clientPubkey: String? = null
    ): String {
        val payload = JSONObject().apply {
            put("device_name", deviceName)
            put("device_id", deviceId)
            put("pin", pin)
            if (!token.isNullOrEmpty()) put("token", token)
            if (protocolVersion != null) put("protocol_version", protocolVersion)
            if (!clientPubkey.isNullOrEmpty()) put("client_pubkey", clientPubkey)
        }
        return envelope("pair_request", payload)
    }

    fun deviceStatus(deviceName: String, batteryLevel: Int, isCharging: Boolean): String {
        val payload = JSONObject().apply {
            put("device_name", deviceName)
            put("battery_level", batteryLevel)
            put("is_charging", isCharging)
        }
        return envelope("device_status", payload)
    }

    fun notification(
        id: String,
        packageName: String,
        appName: String,
        title: String,
        text: String,
        category: String,
        phoneNumber: String? = null
    ): String {
        val payload = JSONObject().apply {
            put("id", id)
            put("package_name", packageName)
            put("app_name", appName)
            put("title", title)
            put("text", text)
            put("category", category)
            if (!phoneNumber.isNullOrEmpty()) put("phone_number", phoneNumber)
        }
        return envelope("notification", payload)
    }

    fun notificationRemoved(id: String): String {
        val payload = JSONObject().apply { put("id", id) }
        return envelope("notification_removed", payload)
    }

    fun callEvent(callId: String, state: String, phoneNumber: String, contactName: String?): String {
        val payload = JSONObject().apply {
            put("call_id", callId)
            put("state", state)
            put("phone_number", phoneNumber)
            if (!contactName.isNullOrEmpty()) put("contact_name", contactName)
        }
        return envelope("call_event", payload)
    }

    fun smsHistory(messages: List<SmsRecord>): String {
        val arr = JSONArray()
        messages.forEach { arr.put(it.toJson()) }
        val payload = JSONObject().apply { put("messages", arr) }
        return envelope("sms_history", payload)
    }

    fun smsReceived(record: SmsRecord): String = envelope("sms_received", record.toJson())

    fun contactsSync(contacts: List<Triple<String, String, String>>): String {
        val arr = JSONArray()
        contacts.forEach { (id, name, phone) ->
            arr.put(JSONObject().apply {
                put("id", id)
                put("name", name)
                put("phone_number", phone)
            })
        }
        return envelope("contacts_sync", JSONObject().apply { put("contacts", arr) })
    }

    fun photosList(items: List<JSONObject>): String {
        val arr = JSONArray()
        items.forEach { arr.put(it) }
        return envelope("photos_list", JSONObject().apply { put("photos", arr) })
    }

    fun photoFull(photoId: String, displayName: String, imageBase64: String): String {
        return envelope("photo_full", JSONObject().apply {
            put("photo_id", photoId)
            put("display_name", displayName)
            put("image_base64", imageBase64)
        })
    }

    fun clipboardUpdate(text: String): String {
        return envelope("clipboard_update", JSONObject().apply { put("text", text) })
    }

    fun filesList(payload: JSONObject): String {
        return envelope("files_list", payload)
    }

    fun otpDetected(code: String, sender: String, preview: String): String {
        return envelope("otp_detected", JSONObject().apply {
            put("code", code)
            put("sender", sender)
            put("preview", preview.take(120))
            put("received_ms", System.currentTimeMillis())
        })
    }

    fun btScreenFrame(jpegBase64: String): String {
        return envelope("bt_screen_frame", JSONObject().apply {
            put("jpeg_base64", jpegBase64)
        })
    }

    fun btFileChunk(
        transferId: String,
        fileName: String,
        fileSize: Long,
        chunkIndex: Int,
        totalChunks: Int,
        dataBase64: String
    ): String {
        return envelope("bt_file_chunk", JSONObject().apply {
            put("transfer_id", transferId)
            put("file_name", fileName)
            put("file_size", fileSize)
            put("chunk_index", chunkIndex)
            put("total_chunks", totalChunks)
            put("data_base64", dataBase64)
        })
    }

    fun btAudioChunk(pcmBase64: String): String {
        return envelope("bt_audio_chunk", JSONObject().apply {
            put("pcm_base64", pcmBase64)
        })
    }

    fun ping(): String = envelope("ping", JSONObject())
}
