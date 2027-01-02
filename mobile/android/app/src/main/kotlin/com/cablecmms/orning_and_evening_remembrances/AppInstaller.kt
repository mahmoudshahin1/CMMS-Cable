package com.cablecmms.orning_and_evening_remembrances

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.FileProvider
import androidx.core.content.pm.PackageInfoCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import kotlin.concurrent.thread

/**
 * Puts a downloaded new version over this one. Android always asks the person; what the
 * app keeps on the phone stays, because it is the same app signed with the same key.
 */
class AppInstaller(private val activity: Activity, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "cmms/update").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "room" -> result.success(activity.cacheDir.usableSpace)
                    "allowed" -> result.success(allowed())
                    "allow" -> {
                        activity.startActivity(
                            Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}")),
                        )
                        result.success(null)
                    }
                    "check" -> {
                        val path = call.argument<String>("path")!!
                        val sha256 = call.argument<String>("sha256")
                        // Reading some 90 MB: not on the thread that draws.
                        thread {
                            val verdict = try { check(path, sha256) } catch (_: Exception) { "broken" }
                            Handler(Looper.getMainLooper()).post { result.success(verdict) }
                        }
                    }
                    "install" -> {
                        install(call.argument<String>("path")!!)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("update_failed", e.message, null)
            }
        }
    }

    /** From Android 8 on the person allows each app by itself to install others. */
    private fun allowed() = Build.VERSION.SDK_INT < 26 || activity.packageManager.canRequestPackageInstalls()

    /** What would go wrong is said before Android's own screen, which only says "not installed". */
    private fun check(path: String, sha256: String?): String {
        if (sha256 != null && hash(File(path)) != sha256.lowercase()) return "broken"
        val packages = activity.packageManager
        val fresh = packages.getPackageArchiveInfo(path, signatureFlag) ?: return "broken"
        if (fresh.packageName != activity.packageName) return "broken"
        val mine = packages.getPackageInfo(activity.packageName, signatureFlag)
        if (PackageInfoCompat.getLongVersionCode(fresh) <= PackageInfoCompat.getLongVersionCode(mine)) return "older"
        val theirs = signers(fresh)
        // Some phones do not say who signed a file that is not installed: Android decides then.
        if (theirs.isNotEmpty() && theirs != signers(mine)) return "other_key"
        return "ok"
    }

    @Suppress("DEPRECATION")
    private val signatureFlag =
        if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES

    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo): Set<Signature> =
        (if (Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners else info.signatures)
            ?.filterNotNull()?.toSet() ?: emptySet()

    private fun hash(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(1 shl 16)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private fun install(path: String) {
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.share", File(path))
        activity.startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                // Its own task: this app is closed while it is being replaced.
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
        )
    }
}
