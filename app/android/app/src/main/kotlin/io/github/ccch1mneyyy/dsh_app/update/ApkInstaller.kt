package io.github.ccch1mneyyy.dsh_app.update

import android.content.Context
import android.content.pm.PackageInfo
import android.os.Build

/** Installed-app metadata shared by workshop storage checks, usage and diagnostics. */
class ApkInstaller(private val context: Context) {
    fun info(): Map<String, Any?> = mapOf("freeBytes" to context.cacheDir.usableSpace)

    companion object {
        fun versionCodeOf(info: PackageInfo): Long =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
    }
}
