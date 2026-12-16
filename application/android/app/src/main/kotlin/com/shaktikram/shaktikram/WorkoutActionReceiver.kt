package com.shaktikram.shaktikram

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * A quick action pressed in the notification (Pause, Resume, +15 s, +30 s, Skip rest). It is handed to the running app,
 * which changes the saved workout exactly as its own buttons do. If the app cannot take it, nothing is changed here and the
 * notification switches to actions that open the app instead (the next press then opens it).
 */
class WorkoutActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.getStringExtra(WorkoutBridge.EXTRA_ACTION) ?: return
        if (!WorkoutBridge.deliver(action)) WorkoutBridge.setReady(context.applicationContext, false)
    }
}
