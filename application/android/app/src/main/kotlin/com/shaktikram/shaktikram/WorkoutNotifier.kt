package com.shaktikram.shaktikram

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log

/**
 * Builds and posts the ongoing workout notification. One notification: the workout clock (the system's own chronometer,
 * so nothing ticks in the app), the open exercise and progress, and quick actions. While a rest runs the clock becomes the
 * rest countdown and the actions become +15 s, +30 s and Skip. The rest-over sound is still the app's own alert (id 9101).
 */
object WorkoutNotifier {
    const val CHANNEL_ID = "workout_live"

    /** Ids from 9000 up are reserved for live notifications; the reminders never touch them. */
    const val NOTIFICATION_ID = 9200

    @Volatile
    var state: WorkoutState? = null

    private const val TAG = "WorkoutNotifier"

    private fun manager(ctx: Context) = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun ensureChannel(ctx: Context) {
        val channel = NotificationChannel(CHANNEL_ID, "Workout in progress", NotificationManager.IMPORTANCE_LOW).apply {
            description = "Shows the running workout, with quick actions. Silent."
            setShowBadge(false)
            lockscreenVisibility = Notification.VISIBILITY_PRIVATE
        }
        manager(ctx).createNotificationChannel(channel)
    }

    // ---- PendingIntents: quick actions go straight to the running app; when it is not running, they open it instead ----

    /** Straight to the app's running Flutter engine (no screen opens). Only used while the app can receive it. */
    private fun broadcast(ctx: Context, action: String): PendingIntent {
        val intent = Intent(ctx, WorkoutActionReceiver::class.java)
            .setAction("com.shaktikram.workout.$action")
            .putExtra(WorkoutBridge.EXTRA_ACTION, action)
        return PendingIntent.getBroadcast(
            ctx, ("b:$action").hashCode(), intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** Opens the app on [action]. Used for Open and Finish always, and for the quick actions when the app is not running. */
    private fun openApp(ctx: Context, action: String): PendingIntent {
        val intent = Intent(ctx, MainActivity::class.java)
            .setAction("com.shaktikram.workout.open.$action")
            .putExtra(WorkoutBridge.EXTRA_ACTION, action)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        return PendingIntent.getActivity(
            ctx, ("a:$action").hashCode(), intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun quick(ctx: Context, action: String): PendingIntent =
        if (WorkoutBridge.ready) broadcast(ctx, action) else openApp(ctx, action)

    @Suppress("DEPRECATION")
    private fun action(label: String, pi: PendingIntent, icon: Int = 0) =
        Notification.Action.Builder(icon, label, pi).build()

    private fun clock(seconds: Long): String {
        val s = maxOf(0L, seconds)
        return "%d:%02d:%02d".format(s / 3600, (s % 3600) / 60, s % 60)
    }

    fun build(ctx: Context, s: WorkoutState, now: Long = System.currentTimeMillis()): Notification {
        ensureChannel(ctx)
        val resting = s.resting(now)

        fun base(): Notification.Builder {
            val b = Notification.Builder(ctx, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_workout)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setLocalOnly(true)
                .setColor(0xFF3B82F6.toInt())
                .setContentIntent(openApp(ctx, "open"))
            if (Build.VERSION.SDK_INT >= 31) b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            when {
                s.paused -> b.setShowWhen(false)
                resting -> b.setWhen(s.restEnd!!).setShowWhen(true).setUsesChronometer(true).setChronometerCountDown(true)
                // now - when = the time since the start without the paused time, counted by the system.
                else -> b.setWhen(s.startedAt + s.pausedSeconds * 1000L).setShowWhen(true).setUsesChronometer(true)
            }
            when {
                s.paused -> {
                    b.addAction(action("Resume", quick(ctx, "resume"), android.R.drawable.ic_media_play))
                    b.addAction(action("Finish", openApp(ctx, "finish")))
                }
                resting -> {
                    b.addAction(action("+15 s", quick(ctx, "rest15")))
                    b.addAction(action("+30 s", quick(ctx, "rest30")))
                    b.addAction(action("Skip rest", quick(ctx, "skipRest")))
                }
                else -> {
                    b.addAction(action("Pause", quick(ctx, "pause"), android.R.drawable.ic_media_pause))
                    b.addAction(action("Finish", openApp(ctx, "finish")))
                }
            }
            return b
        }

        val heading = when {
            s.paused -> "Workout paused"
            resting -> "Resting"
            else -> "Workout in progress"
        }
        val line = s.exercise ?: s.title
        val progress = if (s.exerciseCount > 0) "${s.exercisesDone} of ${s.exerciseCount} exercises" else null
        val details = buildString {
            append(s.title)
            if (progress != null) append(" · ").append(progress)
            append(" · ").append(s.setsDone).append(if (s.setsDone == 1) " set" else " sets")
            if (s.paused) append("\nPaused at ").append(clock(s.elapsedAtPause()))
        }

        // On a locked screen only a plain version shows (no exercise or workout names), with the same quick actions.
        val lockScreen = base().setContentTitle(heading).build()
        val full = base()
            .setContentTitle(heading)
            .setContentText(line)
            .setSubText(s.title)
            .setStyle(Notification.BigTextStyle().bigText("$line\n$details"))
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(lockScreen)
        if (s.exerciseCount > 0) full.setProgress(s.exerciseCount, s.exercisesDone.coerceAtMost(s.exerciseCount), false)
        return full.build()
    }

    /** What a foreground service must show if it is started and the workout is already over. */
    fun placeholder(ctx: Context): Notification {
        ensureChannel(ctx)
        return Notification.Builder(ctx, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_workout)
            .setContentTitle("Workout")
            .setOngoing(true)
            .build()
    }

    /** A new state from the app: show it, starting the foreground service when it is not running. */
    fun update(ctx: Context, s: WorkoutState) {
        state = s
        val svc = WorkoutService.instance
        if (svc != null) {
            post(ctx)
            svc.schedule(s)
            return
        }
        try {
            // Started while the app is in front (a workout begins or is reopened), which Android allows.
            ctx.startForegroundService(Intent(ctx, WorkoutService::class.java))
        } catch (e: Exception) {
            // Not allowed from the background: still show the notification, just not as a foreground service.
            Log.w(TAG, "Foreground service not started: $e")
            post(ctx)
        }
    }

    /** Shows the current state again (the rest ended, or the app became reachable or unreachable for the actions). */
    fun refresh(ctx: Context) {
        if (state != null) post(ctx)
    }

    fun post(ctx: Context) {
        val s = state ?: return
        try {
            manager(ctx).notify(NOTIFICATION_ID, build(ctx, s))
        } catch (e: Exception) {
            Log.w(TAG, "Notification not shown: $e")
        }
    }

    /** The workout ended (finished or discarded): the service stops and the notification goes. */
    fun stop(ctx: Context) {
        state = null
        try {
            ctx.stopService(Intent(ctx, WorkoutService::class.java))
        } catch (e: Exception) {
            Log.w(TAG, "Service not stopped: $e")
        }
        manager(ctx).cancel(NOTIFICATION_ID)
    }
}
