package com.phonelink.mac

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

class PhoneNotificationListener : NotificationListenerService() {

    private val messagingPackages = setOf(
        "com.google.android.apps.messaging",
        "com.android.mms",
        "com.whatsapp",
        "org.telegram.messenger",
        "org.thoughtcrime.securesms",
        "com.Slack",
        "com.discord",
        "com.facebook.orca"
    )

    override fun onListenerConnected() {
        super.onListenerConnected()
        PhoneLinkClient.onDismissNotificationRequested = { key ->
            runCatching { cancelNotification(key) }
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        sbn ?: return
        if (sbn.packageName == packageName) return
        if (sbn.isOngoing) return

        val extras = sbn.notification.extras
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        if (title.isEmpty() && text.isEmpty()) return

        val appName = runCatching {
            val appInfo = packageManager.getApplicationInfo(sbn.packageName, 0)
            packageManager.getApplicationLabel(appInfo).toString()
        }.getOrDefault(sbn.packageName)

        val category = when {
            messagingPackages.contains(sbn.packageName) ||
                sbn.notification.category == Notification.CATEGORY_MESSAGE -> "message"
            sbn.notification.category == Notification.CATEGORY_CALL -> "call"
            sbn.notification.category == Notification.CATEGORY_EMAIL -> "email"
            sbn.notification.category == Notification.CATEGORY_SOCIAL -> "social"
            else -> "other"
        }

        PhoneLinkClient.sendJsonLine(
            Protocol.notification(
                id = sbn.key,
                packageName = sbn.packageName,
                appName = appName,
                title = title.ifEmpty { appName },
                text = text,
                category = category
            )
        )

        OtpExtractor.extract("$title $text")?.let { otp ->
            PhoneLinkClient.sendJsonLine(Protocol.otpDetected(otp, "$appName ($title)", text))
        }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        sbn ?: return
        if (sbn.packageName == packageName) return
        PhoneLinkClient.sendJsonLine(Protocol.notificationRemoved(sbn.key))
    }
}
