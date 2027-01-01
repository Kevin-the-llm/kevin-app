package io.github.kevin_the_llm.kevin

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.AlarmClock

/* Timers and alarms in the phone's clock app (lib/music.dart). Each call
 * gives its answer null when the clock app took it, or a short word for what
 * went wrong. The clock app does not say whether it found the alarm, so it comes
 * to the front after a cancel, and the person sees it there. */
class PhoneClock(private val activity: Activity) {
    private val main = Handler(Looper.getMainLooper())
    private val waiting = ArrayDeque<() -> Unit>()
    private var isClockBusy = false
    private val stopWaiting = Runnable { clockIsDone() }

    fun setTimer(seconds: Int, label: String, answer: (String?) -> Unit) =
        set(Intent(AlarmClock.ACTION_SET_TIMER).putExtra(AlarmClock.EXTRA_LENGTH, seconds),
            label, answer)

    fun setAlarm(hour: Int, minute: Int, label: String, answer: (String?) -> Unit) =
        set(Intent(AlarmClock.ACTION_SET_ALARM)
            .putExtra(AlarmClock.EXTRA_HOUR, hour)
            .putExtra(AlarmClock.EXTRA_MINUTES, minute), label, answer)

    /* [which] is "next", "all", or "only": with more than one alarm, "only"
     * lets the person pick in the clock app. */
    fun cancelAlarm(which: String, answer: (String?) -> Unit) {
        val intent = Intent(AlarmClock.ACTION_DISMISS_ALARM)
        if (which == "next") {
            intent.putExtra(AlarmClock.EXTRA_ALARM_SEARCH_MODE, AlarmClock.ALARM_SEARCH_MODE_NEXT)
        }
        if (which == "all") {
            intent.putExtra(AlarmClock.EXTRA_ALARM_SEARCH_MODE, AlarmClock.ALARM_SEARCH_MODE_ALL)
        }
        start(intent, answer)
    }

    fun cancelAlarmAt(hour: Int, minute: Int, answer: (String?) -> Unit) {
        // Without "is pm" a clock app may ask which half of the day is meant.
        val hourOnClockFace = if (hour == 12) 12 else hour % 12
        start(Intent(AlarmClock.ACTION_DISMISS_ALARM)
            .putExtra(AlarmClock.EXTRA_ALARM_SEARCH_MODE, AlarmClock.ALARM_SEARCH_MODE_TIME)
            .putExtra(AlarmClock.EXTRA_HOUR, hourOnClockFace)
            .putExtra(AlarmClock.EXTRA_MINUTES, minute)
            .putExtra(AlarmClock.EXTRA_IS_PM, hour >= 12), answer)
    }

    /* Sets the new alarm first: when something fails, the person has one
     * alarm too many, and never none. */
    fun changeAlarm(
        oldHour: Int, oldMinute: Int, hour: Int, minute: Int, answer: (String?) -> Unit
    ) = setAlarm(hour, minute, "") { problem ->
        if (problem == null) cancelAlarmAt(oldHour, oldMinute, answer) else answer(problem)
    }

    /* Android lets no other app stop a timer that still runs. This stops the
     * ones that ring, and shows the rest. */
    fun cancelTimer(answer: (String?) -> Unit) {
        // A clock app that can't do this still shows the timers.
        start(Intent(AlarmClock.ACTION_DISMISS_TIMER)) {}
        start(Intent(AlarmClock.ACTION_SHOW_TIMERS), answer)
    }

    /* Kevin is in front again, so the clock app is done with the last step. */
    fun onResume() = clockIsDone()

    /* Set at once: the clock app does not come to the front. */
    private fun set(intent: Intent, label: String, answer: (String?) -> Unit) {
        intent.putExtra(AlarmClock.EXTRA_SKIP_UI, true)
        if (label.isNotBlank()) intent.putExtra(AlarmClock.EXTRA_MESSAGE, label)
        start(intent, answer)
    }

    /* One step at a time: Android's clock app drops a step that comes while
     * it still works on the one before. */
    private fun start(intent: Intent, answer: (String?) -> Unit) {
        waiting.addLast {
            val problem = startNow(intent)
            if (problem != null) clockIsDone()
            answer(problem)
        }
        startNext()
    }

    private fun startNext() {
        if (isClockBusy) return
        val next = waiting.removeFirstOrNull() ?: return
        isClockBusy = true
        main.postDelayed(stopWaiting, LONGEST_WAIT_MILLIS)
        next()
    }

    private fun clockIsDone() {
        main.removeCallbacks(stopWaiting)
        isClockBusy = false
        startNext()
    }

    private fun startNow(intent: Intent): String? =
        try {
            activity.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            null
        } catch (e: ActivityNotFoundException) {
            "missing"
        } catch (e: SecurityException) {
            "refused"
        }

    private companion object {
        const val LONGEST_WAIT_MILLIS = 10_000L
    }
}
