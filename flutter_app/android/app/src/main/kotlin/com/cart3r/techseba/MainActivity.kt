package com.cart3r.techseba

import android.content.ComponentName
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "techseba/icon")
            .setMethodCallHandler { call, result ->
                if (call.method == "setIcon") {
                    val idx = call.argument<Int>("index") ?: 1
                    try {
                        for (i in 1..30) {
                            val state = if (i == idx)
                                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                            else
                                PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                            packageManager.setComponentEnabledSetting(
                                ComponentName(this, "$packageName.Icon$i"),
                                state, PackageManager.DONT_KILL_APP)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ICON", e.message, null)
                    }
                } else result.notImplemented()
            }
    }
}
