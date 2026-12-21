package io.github.ccch1mneyyy.dsh_app.update

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Read-only installed-app metadata retained for workshop storage checks. */
class UpdatePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var installer: ApkInstaller

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        installer = ApkInstaller(binding.applicationContext)
        channel = MethodChannel(binding.binaryMessenger, "dsh/update").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "info" -> result.success(installer.info())
            else -> result.notImplemented()
        }
    }
}
