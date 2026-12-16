package com.shaktikram.shaktikram

import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log

/**
 * Keeps the app alive while a workout is running, and nothing else. It starts when a workout begins (or is reopened), stops
 * when the workout is finished or discarded, never restarts itself, and stops on its own if nothing has changed for
 * [IDLE_LIMIT_MS] (a workout left open overnight). It does no work of its own: the notification is built by
 * [WorkoutNotifier] and the clock is the system chronometer. The only timer is one wake-up when a rest ends, to swap the
 * rest actions back. The workout itself lives in the phone database, so it survives this service being stopped.
 *
 * Foreground type `specialUse` (a user-visible, ongoing workout session with a timer). None of the other types fit: `health`
 * needs sensor permissions, `shortService` ends after about three minutes.
 */
class WorkoutService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val restOver = Runnable { WorkoutNotifier.refresh(applicationContext) }
    private val idle = Runnable { WorkoutNotifier.stop(applicationContext) }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val s = WorkoutNotifier.state
        try {
            // Android requires startForeground soon after startForegroundService, even if the workout has just ended.
            val n = if (s == null) WorkoutNotifier.placeholder(this) else WorkoutNotifier.build(this, s)
            when {
                Build.VERSION.SDK_INT >= 34 -> startForeground(
                    WorkoutNotifier.NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
                )
                Build.VERSION.SDK_INT >= 29 -> startForeground(
                    WorkoutNotifier.NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MANIFEST,
                )
                else -> startForeground(WorkoutNotifier.NOTIFICATION_ID, n)
            }
        } catch (e: Exception) {
            Log.w("WorkoutService", "Could not run in the foreground: $e")
            WorkoutNotifier.post(applicationContext)
            stopSelf()
            return START_NOT_STICKY
        }
        if (s == null) {
            // Nothing to show (the workout already ended): never run empty.
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        schedule(s)
        return START_NOT_STICKY
    }

    /** One wake-up when the rest ends and one safety stop; replaced at every update. */
    fun schedule(s: WorkoutState) {
        handler.removeCallbacks(restOver)
        handler.removeCallbacks(idle)
        val now = System.currentTimeMillis()
        val end = s.restEnd
        if (!s.paused && end != null && end > now) handler.postDelayed(restOver, end - now + 300)
        handler.postDelayed(idle, IDLE_LIMIT_MS)
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        if (instance === this) instance = null
        super.onDestroy()
    }

    companion object {
        /** A workout with no change for this long is not running any more; its notification and service stop. */
        const val IDLE_LIMIT_MS = 12L * 60 * 60 * 1000

        @Volatile
        var instance: WorkoutService? = null
    }
}
