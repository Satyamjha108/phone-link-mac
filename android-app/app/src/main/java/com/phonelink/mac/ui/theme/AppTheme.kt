package com.phonelink.mac.ui.theme

import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.provider.Settings
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.animation.DecelerateInterpolator

/**
 * Cobalt + Sage architectural design tokens for Phone Link Android.
 * Adapts automatically to Android Light & Dark system themes.
 */
class AppTheme(private val context: Context) {
    val isDark: Boolean
        get() = (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES

    val bgCanvas get() = Color.parseColor(if (isDark) "#111214" else "#F7F7F5")
    val surfacePrimary get() = Color.parseColor(if (isDark) "#181A1E" else "#FFFFFF")
    val surfaceSecondary get() = Color.parseColor(if (isDark) "#202329" else "#EFEFEC")
    val borderHairline get() = Color.parseColor(if (isDark) "#2B2F37" else "#E2E2DD")
    val textPrimary get() = Color.parseColor(if (isDark) "#F2F3F5" else "#141517")
    val textSecondary get() = Color.parseColor(if (isDark) "#9CA0AA" else "#57595E")
    val textTertiary get() = Color.parseColor(if (isDark) "#6C717D" else "#8C8F96")

    val accentCobalt get() = Color.parseColor(if (isDark) "#3B82F6" else "#1D4ED8")
    val semanticSage get() = Color.parseColor(if (isDark) "#45B07C" else "#2F7D57")
    val semanticAmber get() = Color.parseColor(if (isDark) "#E5A00D" else "#B45309")
    val semanticCrimson get() = Color.parseColor(if (isDark) "#EF4444" else "#C81E1E")

    fun dp(value: Float): Int = (value * context.resources.displayMetrics.density).toInt()

    fun hairlineCard(
        radiusDp: Float = 12f,
        fill: Int = surfacePrimary,
        stroke: Int = borderHairline
    ): GradientDrawable = GradientDrawable().apply {
        shape = GradientDrawable.RECTANGLE
        cornerRadius = radiusDp * context.resources.displayMetrics.density
        setColor(fill)
        setStroke(maxOf(1, dp(0.75f)), stroke)
    }

    fun animationsEnabled(): Boolean =
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f
}

/**
 * Tactile damped press feedback (0.98x scale + subtle haptic) without extra dependencies.
 */
fun View.attachTactilePress(theme: AppTheme, haptic: Boolean = true) {
    val interpolator = DecelerateInterpolator()
    setOnTouchListener { v, event ->
        if (!theme.animationsEnabled()) return@setOnTouchListener false
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                if (haptic) v.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
                v.animate().scaleX(0.98f).scaleY(0.98f).alpha(0.9f)
                    .setDuration(90).setInterpolator(interpolator).start()
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                v.animate().scaleX(1f).scaleY(1f).alpha(1f)
                    .setDuration(140).setInterpolator(interpolator).start()
            }
        }
        false
    }
}
