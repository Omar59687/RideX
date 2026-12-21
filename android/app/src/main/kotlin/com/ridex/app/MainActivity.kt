package com.ridex.app

import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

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
