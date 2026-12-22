package com.cablecmms.orning_and_evening_remembrances

import android.content.ClipData
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
