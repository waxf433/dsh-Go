package io.github.ccch1mneyyy.dsh_app.voice

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.github.ccch1mneyyy.dsh_app.DshFlutterEngine
import io.github.ccch1mneyyy.dsh_app.wake.WakeWordService
import io.github.ccch1mneyyy.dsh_app.pet.PetOverlay

/**
 * Headless bridge between [WakeWordService] and Dart for the wake-word voice assistant.
 * Native -> Dart: `wake` once per activation, queued until Dart reports `ready`.
 * Dart -> Native: `ready`, `started`, `caption`, `finished`.
 */
class VoiceWakePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var appContext: Context
    private lateinit var channel: MethodChannel

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "shubu/voice")
        channel.setMethodCallHandler(this)
        plugin = this
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        if (plugin === this) {
            PetOverlay.spriteSpeech("wake", false)
            plugin = null
            ready = false
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "ready" -> {
                ready = true
                deliverIfPending()
                result.success(null)
            }
            "started" -> {
                started = true
                result.success(null)
            }
            "caption" -> {
                PetOverlay.spriteSpeech("wake", call.argument<Boolean>("visible") == true &&
                    call.argument<Boolean>("speaking") == true)
                VoiceCaptionOverlay.update(
                    appContext,
                    call.argument<Boolean>("visible") == true,
                    call.argument<String>("status").orEmpty(),
                    call.argument<String>("user").orEmpty(),
                    call.argument<String>("assistant").orEmpty(),
                    call.argument<Int>("closeAfterSeconds"),
                )
                result.success(null)
            }
            "finished" -> {
                PetOverlay.spriteSpeech("wake", false)
                VoiceCaptionOverlay.hide(appContext)
                markFinished()
                WakeWordService.resumeAfterVoice()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    companion object {
        private const val TAG = "ShubuVoiceWake"
        private val main = Handler(Looper.getMainLooper())

        @Volatile private var plugin: VoiceWakePlugin? = null
        @Volatile private var ready = false
        @Volatile private var pending = false
        @Volatile private var active = false
        @Volatile private var started = false

        /** Called from the wake service; starts the cached headless engine if needed. */
        @JvmStatic
        fun wake(context: Context) {
            val app = context.applicationContext
            main.post {
                pending = true
                active = true
                started = false
                VoiceCaptionOverlay.show(app, "正在准备…")
                try {
                    DshFlutterEngine.getOrCreate(app)
                } catch (t: Throwable) {
                    Log.w(TAG, "headless engine start failed", t)
                    pending = false
                    active = false
                    started = false
                    VoiceCaptionOverlay.hide(app)
                    WakeWordService.resumeAfterVoice()
                    return@post
                }
                deliverIfPending()
            }
        }

        @JvmStatic
        fun isActive(): Boolean = active

        @JvmStatic
        fun isStarted(): Boolean = started

        /** Drops a wake Dart never acknowledged; a session already started is left alone. */
        @JvmStatic
        fun cancelPending() {
            pending = false
            if (!started) active = false
        }

        @JvmStatic
        fun markFinished() {
            pending = false
            active = false
            started = false
        }

        private fun deliverIfPending() {
            val current = plugin ?: return
            if (!ready || !pending) return
            pending = false
            current.channel.invokeMethod("wake", null)
        }
    }
}
