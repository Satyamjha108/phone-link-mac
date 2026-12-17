package com.phonelink.mac

import android.content.Context
import android.util.Log

object RootHelper {
    private const val TAG = "RootHelper"
    private const val PREFS = "phone_link_prefs"
    private const val KEY_ROOT_GRANTED = "root_granted"

    fun hasCachedRoot(context: Context): Boolean {
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getBoolean(KEY_ROOT_GRANTED, false)
    }

    fun autoApplyIfPreviouslyGranted(context: Context) {
        if (!hasCachedRoot(context)) return
        Thread {
            grantAllViaRoot(context.applicationContext)
        }.start()
    }

    fun grantAllViaRoot(context: Context): Boolean {
        val pkg = context.packageName
        val script = """
            pm grant $pkg android.permission.READ_PHONE_STATE 2>/dev/null || true
            pm grant $pkg android.permission.READ_CALL_LOG 2>/dev/null || true
            pm grant $pkg android.permission.CALL_PHONE 2>/dev/null || true
            pm grant $pkg android.permission.ANSWER_PHONE_CALLS 2>/dev/null || true
            pm grant $pkg android.permission.READ_CONTACTS 2>/dev/null || true
            pm grant $pkg android.permission.READ_SMS 2>/dev/null || true
            pm grant $pkg android.permission.SEND_SMS 2>/dev/null || true
            pm grant $pkg android.permission.RECEIVE_SMS 2>/dev/null || true
            pm grant $pkg android.permission.RECORD_AUDIO 2>/dev/null || true
            pm grant $pkg android.permission.BLUETOOTH_CONNECT 2>/dev/null || true
            pm grant $pkg android.permission.BLUETOOTH_SCAN 2>/dev/null || true
            pm grant $pkg android.permission.POST_NOTIFICATIONS 2>/dev/null || true
            pm grant $pkg android.permission.CAMERA 2>/dev/null || true
            pm grant $pkg android.permission.READ_MEDIA_IMAGES 2>/dev/null || true
            appops set $pkg PROJECT_MEDIA allow 2>/dev/null || true
            appops set $pkg MANAGE_EXTERNAL_STORAGE allow 2>/dev/null || true
            appops set $pkg RECORD_AUDIO allow 2>/dev/null || true
            appops set $pkg CAPTURE_AUDIO_OUTPUT allow 2>/dev/null || true
            cmd notification allow_listener $pkg/$pkg.PhoneNotificationListener 2>/dev/null || true
            CUR=$(settings get secure enabled_accessibility_services 2>/dev/null)
            SVC="$pkg/$pkg.PhoneRemoteAccessibilityService"
            if [ "${'$'}CUR" = "null" ] || [ -z "${'$'}CUR" ]; then
              settings put secure enabled_accessibility_services "${'$'}SVC" 2>/dev/null || true
            elif ! echo "${'$'}CUR" | grep -q "${'$'}SVC"; then
              settings put secure enabled_accessibility_services "${'$'}CUR:${'$'}SVC" 2>/dev/null || true
            fi
            settings put secure accessibility_enabled 1 2>/dev/null || true
        """.trimIndent()

        return runCatching {
            val proc = ProcessBuilder("su", "-c", script)
                .redirectErrorStream(true)
                .start()
            val exit = proc.waitFor()
            val ok = exit == 0
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putBoolean(KEY_ROOT_GRANTED, ok).apply()
            Log.i(TAG, "Root grant finished exit=$exit")
            ok
        }.getOrElse {
            Log.w(TAG, "Root grant failed: ${it.message}")
            false
        }
    }
}
