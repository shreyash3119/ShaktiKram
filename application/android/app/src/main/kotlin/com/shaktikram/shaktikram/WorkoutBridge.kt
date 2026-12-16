package com.shaktikram.shaktikram

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * The link between the notification and the app's Dart code (channel `shaktikram/workout_notification`).
 *
 * To the app: `update` (a new [WorkoutState]), `stop`, `ready` (the app can take quick actions now) and `takeLaunchAction`
 * (the action that opened the app, if any). From the app's side Android calls back `action` with one of: pause, resume,
 * rest15, rest30, skipRest, open, finish.
 *
 * [ready] is true only while the app's Dart code is running and listening. Then the quick actions are delivered to it
 * directly, without opening a screen. When it is false they open the app instead (Android does not let a background
 * receiver open screens), and the app performs the action on opening.
 */
object WorkoutBridge {
    private const val CHANNEL = "shaktikram/workout_notification"
    const val EXTRA_ACTION = "shaktikram_workout_action"

    @Volatile
    private var channel: MethodChannel? = null

    @Volatile
    var ready = false
        private set

    @Volatile
    private var launchAction: String? = null

    fun attach(ctx: Context, messenger: BinaryMessenger) {
        val ch = MethodChannel(messenger, CHANNEL)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) result.error("bad_args", "update needs a map", null) else {
                        WorkoutNotifier.update(ctx, WorkoutState.from(args))
                        result.success(true)
                    }
                }
                "stop" -> {
                    WorkoutNotifier.stop(ctx)
                    result.success(true)
                }
                "ready" -> {
                    setReady(ctx, true)
                    result.success(true)
                }
                "takeLaunchAction" -> {
                    result.success(launchAction)
                    launchAction = null
                }
                else -> result.notImplemented()
            }
        }
    }

    /** The app's engine is going away: the quick actions open the app until it is back. */
    fun detach(ctx: Context) {
        channel?.setMethodCallHandler(null)
        channel = null
        setReady(ctx, false)
    }

    fun setReady(ctx: Context, value: Boolean) {
        if (ready == value) return
        ready = value
        WorkoutNotifier.refresh(ctx)
    }

    /** Sends a quick action to the app. False when the app is not listening. */
    fun deliver(action: String): Boolean {
        val ch = channel ?: return false
        if (!ready) return false
        ch.invokeMethod("action", action)
        return true
    }

    /** The app was opened by a notification action (Open, Finish, or a quick action while it was not running). */
    fun onLaunchAction(action: String) {
        if (ready && deliver(action)) return
        launchAction = action
    }
}
