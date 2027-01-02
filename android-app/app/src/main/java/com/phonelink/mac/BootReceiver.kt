package com.phonelink.mac

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat

/**
 * Automatically restarts `PhoneLinkForegroundService` on device boot or when plugged in
 * to charge, provided the user has already paired once (`session_token` exists).
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action != Intent.ACTION_BOOT_COMPLETED && action != Intent.ACTION_POWER_CONNECTED) return

        val prefs = context.getSharedPreferences("phone_link_prefs", Context.MODE_PRIVATE)
        val hasToken = !prefs.getString("session_token", null).isNullOrEmpty()
        if (!hasToken) return
        if (PhoneLinkClient.isConnected()) return

        val serviceIntent = Intent(context, PhoneLinkForegroundService::class.java).apply {
            putExtra(PhoneLinkForegroundService.EXTRA_HOST, prefs.getString("last_host", "").orEmpty())
            putExtra(PhoneLinkForegroundService.EXTRA_REMOTE_HOST, prefs.getString("remote_host", "").orEmpty())
            putExtra(PhoneLinkForegroundService.EXTRA_PORT, prefs.getInt("last_port", 48721))
            putExtra(PhoneLinkForegroundService.EXTRA_PIN, "")
        }
        runCatching {
            ContextCompat.startForegroundService(context, serviceIntent)
        }
    }
}
