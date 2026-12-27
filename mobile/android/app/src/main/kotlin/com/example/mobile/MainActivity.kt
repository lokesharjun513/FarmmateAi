package com.example.mobile

import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.provider.Settings
import android.view.WindowInsets
import android.view.WindowManager
import kotlin.math.max
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        // Edge-to-edge from the very first frame (native splash through the
        // Flutter UI): transparent system bars, layout behind cutout and
        // gesture/three-button navigation areas. Flutter's AnnotatedRegion
        // controls icon brightness per theme.
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
        super.onCreate(savedInstanceState)
        // Older Android releases can letterbox the Flutter surface at a cutout
        // even when system bars are transparent.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        // Defensive: some OEM themes still show a native title/ActionBar even
        // when windowActionBar=false. The connection screen has no toolbar.
        actionBar?.hide()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "farmmate/insets",
        ).setMethodCallHandler { call, result ->
            if (call.method == "statusBarTopDp") {
                val insets = window.decorView.rootWindowInsets
                val topPx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    insets?.getInsetsIgnoringVisibility(
                        WindowInsets.Type.statusBars(),
                    )?.top ?: 0
                } else {
                    @Suppress("DEPRECATION")
                    insets?.systemWindowInsetTop ?: 0
                }
                val cutoutBottom = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    insets?.displayCutout?.boundingRectTop?.bottom ?: 0
                } else {
                    0
                }
                result.success(max(topPx, cutoutBottom) / resources.displayMetrics.density)
            } else {
                result.notImplemented()
            }
        }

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
