package com.shaktikram.shaktikram

import android.app.ActivityManager
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Health Connect's permission screen needs a FragmentActivity.
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleWorkoutAction(intent)
    }

    // singleTop: a notification action reaches the running activity here.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleWorkoutAction(intent)
    }

    /** The ongoing workout notification opened the app (Open, Finish, or a quick action while the app was not running). */
    private fun handleWorkoutAction(intent: Intent?) {
        val action = intent?.getStringExtra(WorkoutBridge.EXTRA_ACTION) ?: return
        intent.removeExtra(WorkoutBridge.EXTRA_ACTION) // not again after a restart of the activity
        WorkoutBridge.onLaunchAction(action)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        WorkoutBridge.detach(applicationContext)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        WorkoutBridge.attach(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        // Read-only questions about what Android allows the app to do in the background, and shortcuts to the system
        // screens where the owner can change it. Nothing here asks for a permission or changes a setting by itself.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(status())
                "openBatterySettings" -> result.success(open(batteryList(), appDetails()))
                "openAppSettings" -> result.success(open(appDetails()))
                "openNotificationSettings" -> result.success(open(notificationSettings(), appDetails()))
                else -> result.notImplemented()
            }
        }
    }

    private fun status(): Map<String, Any?> {
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        val sdk = Build.VERSION.SDK_INT
        var restricted: Boolean? = null
        var bucket: Int? = null
        if (sdk >= Build.VERSION_CODES.P) {
            try {
                restricted = (getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).isBackgroundRestricted
            } catch (e: Exception) {
            }
            try {
                // The app's own bucket can be read without any permission: 10 active, 20 working set, 30 frequent,
                // 40 rare, 45 restricted.
                bucket = (getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager).appStandbyBucket
            } catch (e: Exception) {
            }
        }
        return mapOf(
            "ignoringBatteryOptimizations" to power.isIgnoringBatteryOptimizations(packageName),
            "backgroundRestricted" to restricted,
            "standbyBucket" to bucket,
            "sdk" to sdk,
        )
    }

    /** Tries the screens in order and reports whether one of them opened. */
    private fun open(vararg intents: Intent): Boolean {
        for (intent in intents) {
            try {
                startActivity(intent)
                return true
            } catch (e: Exception) {
            }
        }
        return false
    }

    // The list of apps with battery optimisation, where the owner picks ShaktiKram. This is only a shortcut: the app never
    // asks Android to exempt it by itself.
    private fun batteryList() = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)

    private fun appDetails() =
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))

    private fun notificationSettings() =
        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)

    companion object {
        private const val CHANNEL = "shaktikram/background"
    }
}
