package com.phonelink.mac

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.os.Build
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

class PhoneRemoteAccessibilityService : AccessibilityService() {

    companion object {
        @Volatile
        var instance: PhoneRemoteAccessibilityService? = null
            private set

        @Volatile
        private var autoConfirmUntilMs: Long = 0L

        /**
         * Arms a short 10-second window so a Mac-initiated MediaProjection consent dialog
         * is auto-confirmed without walking over to tap the phone.
         */
        fun armMediaProjectionAutoConfirm(windowMs: Long = 10_000L) {
            autoConfirmUntilMs = System.currentTimeMillis() + windowMs
        }

        private val CONFIRM_LABELS = listOf("start now", "start", "share screen", "allow")
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (System.currentTimeMillis() > autoConfirmUntilMs) return
        val pkg = event?.packageName?.toString().orEmpty()
        // Only act on Android SystemUI media-projection consent dialogs.
        if (!pkg.contains("systemui", ignoreCase = true)) return
        val root = rootInActiveWindow ?: return
        if (clickMatchingButton(root, CONFIRM_LABELS)) {
            autoConfirmUntilMs = 0L
        }
    }

    private fun clickMatchingButton(node: AccessibilityNodeInfo, labels: List<String>): Boolean {
        val text = node.text?.toString()?.trim()?.lowercase().orEmpty()
        if (node.isClickable && labels.any { text == it }) {
            return node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
        }
        for (i in 0 until node.childCount) {
            val child = node.getChild(i) ?: continue
            if (clickMatchingButton(child, labels)) return true
        }
        return false
    }
    override fun onInterrupt() {}

    fun performTap(xNorm: Double, yNorm: Double) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
        val dm = resources.displayMetrics
        val x = (xNorm.coerceIn(0.0, 1.0) * dm.widthPixels).toFloat()
        val y = (yNorm.coerceIn(0.0, 1.0) * dm.heightPixels).toFloat()
        val path = Path().apply { moveTo(x, y) }
        val stroke = GestureDescription.StrokeDescription(path, 0, 50)
        dispatchGesture(GestureDescription.Builder().addStroke(stroke).build(), null, null)
    }

    fun performSwipe(x1Norm: Double, y1Norm: Double, x2Norm: Double, y2Norm: Double) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
        val dm = resources.displayMetrics
        val x1 = (x1Norm.coerceIn(0.0, 1.0) * dm.widthPixels).toFloat()
        val y1 = (y1Norm.coerceIn(0.0, 1.0) * dm.heightPixels).toFloat()
        val x2 = (x2Norm.coerceIn(0.0, 1.0) * dm.widthPixels).toFloat()
        val y2 = (y2Norm.coerceIn(0.0, 1.0) * dm.heightPixels).toFloat()
        val path = Path().apply {
            moveTo(x1, y1)
            lineTo(x2, y2)
        }
        val stroke = GestureDescription.StrokeDescription(path, 0, 260)
        dispatchGesture(GestureDescription.Builder().addStroke(stroke).build(), null, null)
    }

    fun performNav(action: String) {
        when (action) {
            "back" -> performGlobalAction(GLOBAL_ACTION_BACK)
            "home" -> performGlobalAction(GLOBAL_ACTION_HOME)
            "recents" -> performGlobalAction(GLOBAL_ACTION_RECENTS)
        }
    }
}
