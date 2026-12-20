package io.github.ccch1mneyyy.dsh_app.voice

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.github.ccch1mneyyy.dsh_app.pet.PetOverlay

/**
 * Wake-word captions, drawn in the pet's own native bubble (the same one
 * 「嗨，出错了」 uses) so the speech comes out of her, not from a separate window.
 * The pet overlay owns placement, wrapping and the tail.
 */
object VoiceCaptionOverlay {
    private val main = Handler(Looper.getMainLooper())

    @JvmStatic
    fun show(context: Context, status: String) {
        show(context, status, "", "")
    }

    @JvmStatic
    fun show(context: Context, status: String, user: String, assistant: String) {
        update(context, true, status, user, assistant)
    }

    @JvmStatic
    fun update(context: Context, visible: Boolean, status: String, user: String, assistant: String, closeAfterSeconds: Int? = null) {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            main.post { update(context, visible, status, user, assistant, closeAfterSeconds) }
            return
        }
        main.removeCallbacksAndMessages(context)
        if (!visible) {
            PetOverlay.setVoiceCaption(null, null)
            return
        }
        val speaking = assistant.trim()
        val said = user.trim()
        val state = status.trim()
        val line = speaking.ifEmpty { said.ifEmpty { state.ifEmpty { "舒布" } } }
        val detail = when {
            speaking.isNotEmpty() && said.isNotEmpty() -> "你：$said"
            (speaking.isNotEmpty() || said.isNotEmpty()) && state.isNotEmpty() -> state
            else -> null
        }
        PetOverlay.setVoiceCaption(line, detail)
        if (closeAfterSeconds != null && closeAfterSeconds > 0) {
            main.postAtTime({ PetOverlay.setVoiceCaption(null, null) }, context, android.os.SystemClock.uptimeMillis() + closeAfterSeconds * 1000L)
        }
    }

    @JvmStatic
    fun hide(context: Context) {
        update(context, false, "", "", "")
    }
}
