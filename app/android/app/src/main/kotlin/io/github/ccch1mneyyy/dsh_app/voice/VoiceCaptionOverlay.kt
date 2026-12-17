package io.github.ccch1mneyyy.dsh_app.voice

import android.content.Context
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView

/**
 * Small bottom-screen caption shown while the wake-word voice session runs headlessly.
 * The window is an application overlay, non-focusable and non-touchable, so the user keeps
 * using whatever app is in front. All window changes happen on the main thread.
 */
object VoiceCaptionOverlay {
    private const val TAG = "ShubuVoiceCaption"
    private val BG = 0xCC141418.toInt()
    private val STATUS_COLOR = 0xB3FFFFFF.toInt()
    private val USER_COLOR = 0xFFFFFFFF.toInt()
    private val ASSISTANT_COLOR = 0xFFCDE7FF.toInt()

    private val main = Handler(Looper.getMainLooper())
    private var overlayView: View? = null
    private var windowManager: WindowManager? = null
    private var statusView: TextView? = null
    private var userView: TextView? = null
    private var assistantView: TextView? = null

    @JvmStatic
    fun show(context: Context, status: String) {
        show(context, status, "", "")
    }

    @JvmStatic
    fun show(context: Context, status: String, user: String, assistant: String) {
        val app = context.applicationContext
        onMain { render(app, status, user, assistant) }
    }

    @JvmStatic
    fun update(context: Context, visible: Boolean, status: String, user: String, assistant: String) {
        val app = context.applicationContext
        onMain {
            if (visible) render(app, status, user, assistant) else hideOnMain()
        }
    }

    @JvmStatic
    fun hide(context: Context) {
        onMain { hideOnMain() }
    }

    private fun onMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) block()
        else main.post { block() }
    }

    private fun render(context: Context, status: String, user: String, assistant: String) {
        if (!canDraw(context)) {
            hideOnMain()
            return
        }
        val currentStatus = statusView
        if (currentStatus != null) {
            setLine(currentStatus, status)
            setLine(userView, user)
            setLine(assistantView, assistant)
            return
        }
        val manager = context.getSystemService(WindowManager::class.java) ?: return
        val card = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            val horizontal = dp(context, 16)
            val vertical = dp(context, 10)
            setPadding(horizontal, vertical, horizontal, vertical)
            background = GradientDrawable().apply {
                setColor(BG)
                setCornerRadius(dp(context, 20).toFloat())
            }
        }
        val newStatus = line(context, 12f, STATUS_COLOR).also { setLine(it, status) }
        val newUser = line(context, 15f, USER_COLOR).also { setLine(it, user) }
        val newAssistant = line(context, 15f, ASSISTANT_COLOR).also { setLine(it, assistant) }
        card.addView(newStatus)
        card.addView(newUser)
        card.addView(newAssistant)

        val root = FrameLayout(context).apply {
            val side = dp(context, 16)
            setPadding(side, 0, side, 0)
            addView(card, FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER_HORIZONTAL,
            ))
        }
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            y = dp(context, 96)
        }
        try {
            manager.addView(root, params)
            overlayView = root
            windowManager = manager
            statusView = newStatus
            userView = newUser
            assistantView = newAssistant
        } catch (e: Exception) {
            Log.w(TAG, "caption add failed", e)
        }
    }

    private fun hideOnMain() {
        val view = overlayView ?: return
        val manager = windowManager
        overlayView = null
        windowManager = null
        statusView = null
        userView = null
        assistantView = null
        if (manager == null) return
        try {
            manager.removeViewImmediate(view)
        } catch (e: Exception) {
            Log.w(TAG, "caption remove failed", e)
        }
    }

    private fun canDraw(context: Context): Boolean =
        try {
            Settings.canDrawOverlays(context)
        } catch (_: Exception) {
            false
        }

    private fun line(context: Context, size: Float, color: Int): TextView =
        TextView(context).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
            setTextColor(color)
            maxLines = 3
            val vertical = dp(context, 2)
            setPadding(0, vertical, 0, vertical)
        }

    private fun setLine(view: TextView?, value: String) {
        if (view == null) return
        view.text = value
        view.visibility = if (value.isEmpty()) View.GONE else View.VISIBLE
    }

    private fun dp(context: Context, value: Int): Int =
        (value * context.resources.displayMetrics.density + 0.5f).toInt()
}
