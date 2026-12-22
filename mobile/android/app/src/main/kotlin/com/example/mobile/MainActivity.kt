package com.example.mobile

import android.content.Intent
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "farmmate/network_settings",
        ).setMethodCallHandler { call, result ->
            if (call.method != "openInternetSettings") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            // Never silently enable radios: only open the system panel.
            val candidates = mutableListOf<Intent>()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                candidates.add(Intent(Settings.Panel.ACTION_INTERNET_CONNECTIVITY))
            }
            candidates.add(Intent(Settings.ACTION_WIFI_SETTINGS))
            candidates.add(Intent(Settings.ACTION_WIRELESS_SETTINGS))

            for (intent in candidates) {
                try {
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(true)
                    return@setMethodCallHandler
                } catch (_: Exception) {
                    // Try the next supported panel.
                }
            }

            result.success(false)
        }
    }
}
