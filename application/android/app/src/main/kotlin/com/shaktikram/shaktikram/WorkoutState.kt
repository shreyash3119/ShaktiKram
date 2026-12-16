package com.shaktikram.shaktikram

/**
 * What the ongoing workout notification shows. The app (Dart) sends it whenever the workout changes; it is worked out from
 * the saved workout, so nothing here is the source of truth. All times are epoch milliseconds.
 */
data class WorkoutState(
    val title: String,
    /** When the workout started. */
    val startedAt: Long,
    /** Whole seconds already spent paused (earlier pauses). */
    val pausedSeconds: Int,
    /** When the current pause began, or null when the workout is running. */
    val pausedAt: Long?,
    /** When the rest ends, or null when no rest is running. */
    val restEnd: Long?,
    val exercise: String?,
    val exerciseNumber: Int,
    val exerciseCount: Int,
    val exercisesDone: Int,
    val setsDone: Int,
) {
    val paused: Boolean get() = pausedAt != null

    /** Seconds of workout time at the moment of the current pause. */
    fun elapsedAtPause(): Long {
        val at = pausedAt ?: return 0
        return maxOf(0L, (at - startedAt) / 1000 - pausedSeconds)
    }

    fun resting(now: Long): Boolean = !paused && restEnd != null && restEnd > now

    companion object {
        fun from(m: Map<*, *>): WorkoutState {
            fun long(k: String): Long? = (m[k] as? Number)?.toLong()
            fun int(k: String): Int = (m[k] as? Number)?.toInt() ?: 0
            return WorkoutState(
                title = (m["title"] as? String)?.takeIf { it.isNotBlank() } ?: "Workout",
                startedAt = long("startedAt") ?: System.currentTimeMillis(),
                pausedSeconds = int("pausedSeconds"),
                pausedAt = long("pausedAt"),
                restEnd = long("restEnd"),
                exercise = (m["exercise"] as? String)?.takeIf { it.isNotBlank() },
                exerciseNumber = int("exerciseNumber"),
                exerciseCount = int("exerciseCount"),
                exercisesDone = int("exercisesDone"),
                setsDone = int("setsDone"),
            )
        }
    }
}
