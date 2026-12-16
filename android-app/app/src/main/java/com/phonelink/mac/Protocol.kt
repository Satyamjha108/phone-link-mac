package com.phonelink.mac

import org.json.JSONObject

object Protocol {
    fun envelope(type: String, payload: JSONObject): String {
        return JSONObject().apply {
            put("type", type)
            put("timestamp", System.currentTimeMillis())
            put("payload", payload)
        }.toString()
    }

    fun pairRequest(deviceName: String, deviceId: String, pin: String, token: String?): String {
        val payload = JSONObject().apply {
            put("device_name", deviceName)
            put("device_id", deviceId)
            put("pin", pin)
            if (!token.isNullOrEmpty()) put("token", token)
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

    fun ping(): String = envelope("ping", JSONObject())
}
