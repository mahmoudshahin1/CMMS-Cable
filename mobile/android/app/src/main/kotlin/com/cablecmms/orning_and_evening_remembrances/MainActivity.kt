package com.cablecmms.orning_and_evening_remembrances

import android.Manifest
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var watch: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Rebuilt by Android with the intent it had before: that tap was already handled.
        if (savedInstanceState != null) intent?.removeExtra(WatchService.EXTRA_ORDER)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        watch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cmms/watch")
        watch?.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> {
                        askToNotify()
                        WatchService.start(
                            applicationContext,
                            call.argument<String>("url")!!,
                            call.argument<String>("key")!!,
                            call.argument<String>("secret")!!,
                            call.argument<Boolean>("arabic") ?: true,
                            call.argument<Number>("until")!!.toLong(),
                        )
                        result.success(null)
                    }
                    "stop" -> {
                        WatchService.stop(applicationContext)
                        result.success(null)
                    }
                    "alive" -> result.success(WatchService.running)
                    "takeOrder" -> result.success(takeOrder(intent))
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("watch_failed", e.message, null)
            }
        }
        AppInstaller(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cmms/share").setMethodCallHandler { call, result ->
            if (call.method != "shareFile") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                shareFile(call.argument<String>("path")!!, call.argument<String>("type")!!)
                result.success(null)
            } catch (e: Exception) {
                result.error("share_failed", e.message, null)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        WatchService.appVisible = true
    }

    override fun onPause() {
        WatchService.appVisible = false
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        takeOrder(intent)?.let { watch?.invokeMethod("openOrder", it) }
    }

    /** The report behind the notification that was tapped, once. */
    private fun takeOrder(from: Intent?): Map<String, String?>? {
        // Reopened from the recent apps: that notification was already opened.
        if (from == null || from.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        val order = from.getStringExtra(WatchService.EXTRA_ORDER) ?: return null
        val notification = from.getStringExtra(WatchService.EXTRA_NOTIFICATION)
        from.removeExtra(WatchService.EXTRA_ORDER)
        return mapOf("order" to order, "id" to notification)
    }

    private fun askToNotify() {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
        }
    }

    /** Opens the phone's share sheet; the chosen app may only read this one file. */
    private fun shareFile(path: String, type: String) {
        val uri = FileProvider.getUriForFile(this, "$packageName.share", File(path))
        val send = Intent(Intent.ACTION_SEND)
            .setType(type)
            .putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        send.clipData = ClipData.newRawUri(null, uri)
        startActivity(Intent.createChooser(send, null))
    }
}
