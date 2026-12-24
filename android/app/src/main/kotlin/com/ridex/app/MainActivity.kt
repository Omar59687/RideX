package com.ridex.app

import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "ridex/maps_configuration",
        ).setMethodCallHandler { call, result ->
            if (call.method == "isConfigured") {
                result.success(hasMapsApiKey())
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "ridex/receipt_pdf",
        ).setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            if (path.isNullOrBlank()) {
                result.error("INVALID_PATH", "Receipt PDF path is required.", null)
                return@setMethodCallHandler
            }
            val file = File(path)
            if (!file.exists()) {
                result.error("NOT_FOUND", "Receipt PDF file does not exist.", null)
                return@setMethodCallHandler
            }
            try {
                val uri = FileProvider.getUriForFile(
                    this,
                    "$packageName.fileprovider",
                    file,
                )
                when (call.method) {
                    "openPdf" -> {
                        val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/pdf")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        try {
                            startActivity(viewIntent)
                            result.success("opened")
                        } catch (_: ActivityNotFoundException) {
                            val title = call.argument<String>("title") ?: "RideX Receipt"
                            launchShareChooser(uri, title)
                            result.success("shared")
                        }
                    }

                    "sharePdf" -> {
                        val title = call.argument<String>("title") ?: "RideX Receipt"
                        launchShareChooser(uri, title)
                        result.success("shared")
                    }

                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("PDF_ACTION_FAILED", e.message, null)
            }
        }
    }

    private fun launchShareChooser(uri: android.net.Uri, title: String) {
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = "application/pdf"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, title)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(shareIntent, title).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(chooser)
    }

    private fun hasMapsApiKey(): Boolean {
        val applicationInfo = packageManager.getApplicationInfo(
            packageName,
            PackageManager.GET_META_DATA,
        )
        val metadata = applicationInfo.metaData ?: return false
        val enabled = metadata.getBoolean("com.ridex.maps.ENABLED", false)
        val key = metadata.getString("com.google.android.geo.API_KEY")
        val normalizedKey = key?.trim()?.lowercase() ?: return false
        val isPlaceholder = listOf(
            "replace_with",
            "replace-with",
            "your_key",
            "your-key",
            "placeholder",
        ).any(normalizedKey::contains)
        return enabled && normalizedKey.isNotEmpty() && !isPlaceholder
    }
}
