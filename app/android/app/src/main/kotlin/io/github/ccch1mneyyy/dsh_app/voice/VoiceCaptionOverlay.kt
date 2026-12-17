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
import io.github.ccch1mneyyy.dsh_app.pet.PetOverlay

/**
 * Speech bubble shown while the wake-word voice session runs headlessly. It hangs
 * beside the floating pet when she is on screen, so the reply comes out of her
 * rather than from a bar at the bottom of the screen. The window is an application
 * overlay, non-focusable and non-touchable; all changes happen on the main thread.
 */
object VoiceCaptionOverlay {
    private const val TAG = "ShubuVoiceCaption"
    private val BG = 0xCC141418.toInt()
    private val STATUS_COLOR = 0xB3FFFFFF.toInt()
    private val USER_COLOR = 0xFFFFFFFF.toInt()
    private val ASSISTANT_COLOR = 0xFFCDE7FF.toInt()

    private val main = Handler(Looper.getMainLooper())
    private var overlayView: FrameLayout? = null
    private var cardView: LinearLayout? = null
    private var windowManager: WindowManager? = null
    private var statusView: TextView? = null
    private var userView: TextView? = null
    private var assistantView: TextView? = null
    private val follow = object : Runnable {
        override fun run() {
            val root = overlayView ?: return
            val card = cardView ?: return
            val manager = windowManager ?: return
            try {
                manager.updateViewLayout(root, place(root.context, root, card))
                main.postDelayed(this, 700L)
            } catch (e: Exception) {
                Log.w(TAG, "caption follow failed", e)
            }
        }
    }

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
        val manager = context.getSystemService(WindowManager::class.java) ?: return
        var root = overlayView
        var card = cardView
        if (root == null || card == null) {
            val newCard = LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(context, 14), dp(context, 9), dp(context, 14), dp(context, 9))
                background = GradientDrawable().apply {
                    setColor(BG)
                    setCornerRadius(dp(context, 20).toFloat())
                }
            }
            val newStatus = line(context, 12f, STATUS_COLOR, 1)
            val newUser = line(context, 15f, USER_COLOR, 2)
            val newAssistant = line(context, 15f, ASSISTANT_COLOR, 3)
            newCard.addView(newStatus)
            newCard.addView(newUser)
            newCard.addView(newAssistant)
            root = FrameLayout(context).apply {
                addView(newCard, FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.WRAP_CONTENT,
                    FrameLayout.LayoutParams.WRAP_CONTENT,
                    Gravity.CENTER_HORIZONTAL,
                ))
            }
            overlayView = root
            cardView = newCard
            windowManager = manager
            statusView = newStatus
            userView = newUser
            assistantView = newAssistant
            card = newCard
        }
        val bubble = root ?: return
        val cardLayout = card ?: return
        setLine(statusView, status.ifBlank { "舒布" })
        setLine(userView, user)
        setLine(assistantView, assistant)
        val params = place(context, bubble, cardLayout)
        try {
            if (bubble.isAttachedToWindow) {
                manager.updateViewLayout(bubble, params)
            } else {
                manager.addView(bubble, params)
            }
            main.removeCallbacks(follow)
            main.postDelayed(follow, 700L)
        } catch (e: Exception) {
            Log.w(TAG, "caption window failed", e)
            hideOnMain()
        }
    }

    /** Put the bubble above the pet (or below when there is no room above). */
    private fun place(context: Context, root: FrameLayout, card: LinearLayout): WindowManager.LayoutParams {
        val dm = context.resources.displayMetrics
        val margin = dp(context, 10)
        val available = (dm.widthPixels - margin * 2).coerceAtLeast(1)
        val maxWidth = (dm.widthPixels * 0.72f).toInt().coerceIn(minOf(dp(context, 180), available), available)
        val anchor = PetOverlay.captionBounds()
        val rightSide = anchor != null && anchor.centerX() >= dm.widthPixels / 2
        val alignment = when {
            anchor == null || anchor.width() <= 0 || anchor.height() <= 0 -> Gravity.CENTER_HORIZONTAL
            rightSide -> Gravity.END
            else -> Gravity.START
        }
        (card.layoutParams as? FrameLayout.LayoutParams)?.let {
            it.gravity = alignment
            card.layoutParams = it
        }
        root.measure(
            View.MeasureSpec.makeMeasureSpec(maxWidth, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED),
        )
        val height = root.measuredHeight.coerceAtLeast(dp(context, 44))
        val x: Int
        val y: Int
        if (anchor != null && anchor.width() > 0 && anchor.height() > 0) {
            val maxX = (dm.widthPixels - maxWidth - margin).coerceAtLeast(margin)
            x = if (rightSide) {
                (anchor.right - maxWidth).coerceIn(margin, maxX)
            } else {
                anchor.left.coerceIn(margin, maxX)
            }
            val above = anchor.top - height - margin
            val below = anchor.bottom + margin
            y = when {
                above >= margin -> above
                below + height <= dm.heightPixels - margin -> below
                else -> (dm.heightPixels - height - margin).coerceAtLeast(margin)
            }
        } else {
            x = ((dm.widthPixels - maxWidth) / 2).coerceAtLeast(0)
            y = (dm.heightPixels - height - dp(context, 96)).coerceAtLeast(margin)
        }
        return WindowManager.LayoutParams(
            maxWidth,
            height,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            this.x = x
            this.y = y
        }
    }

    private fun hideOnMain() {
        val view = overlayView
        val manager = windowManager
        main.removeCallbacks(follow)
        overlayView = null
        cardView = null
        windowManager = null
        statusView = null
        userView = null
        assistantView = null
        if (view == null || manager == null) return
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

    private fun line(context: Context, size: Float, color: Int, max: Int): TextView =
        TextView(context).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
            setTextColor(color)
            maxLines = max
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
