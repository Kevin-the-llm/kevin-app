package io.github.kevin_the_llm.kevin

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.AlarmClock

/* Timers and alarms in the phone's clock app (lib/music.dart). Each call
 * answers null when the clock app took it, or a short word for what went
 * wrong. The clock app does not say whether it found the alarm, so it comes
 * to the front after a cancel, and the person sees it there. */
class PhoneClock(private val activity: Activity) {
    fun setTimer(seconds: Int, label: String): String? =
        set(Intent(AlarmClock.ACTION_SET_TIMER).putExtra(AlarmClock.EXTRA_LENGTH, seconds), label)

    fun setAlarm(hour: Int, minute: Int, label: String): String? =
        set(Intent(AlarmClock.ACTION_SET_ALARM)
            .putExtra(AlarmClock.EXTRA_HOUR, hour)
            .putExtra(AlarmClock.EXTRA_MINUTES, minute), label)

    /* [which] is "next", "all", or "only": with more than one alarm, "only"
     * lets the person pick in the clock app. */
    fun cancelAlarm(which: String): String? {
        val intent = Intent(AlarmClock.ACTION_DISMISS_ALARM)
        if (which == "next") {
            intent.putExtra(AlarmClock.EXTRA_ALARM_SEARCH_MODE, AlarmClock.ALARM_SEARCH_MODE_NEXT)
        }
        if (which == "all") {
            intent.putExtra(AlarmClock.EXTRA_ALARM_SEARCH_MODE, AlarmClock.ALARM_SEARCH_MODE_ALL)
        }
        return start(intent)
    }

    fun cancelAlarmAt(hour: Int, minute: Int): String? {
        // Without "is pm" a clock app may ask which half of the day is meant.
        val hourOnClockFace = if (hour == 12) 12 else hour % 12
        return start(Intent(AlarmClock.ACTION_DISMISS_ALARM)
            .putExtra(AlarmClock.EXTRA_ALARM_SEARCH_MODE, AlarmClock.ALARM_SEARCH_MODE_TIME)
            .putExtra(AlarmClock.EXTRA_HOUR, hourOnClockFace)
            .putExtra(AlarmClock.EXTRA_MINUTES, minute)
            .putExtra(AlarmClock.EXTRA_IS_PM, hour >= 12))
    }

    /* Sets the new alarm first: when something fails, the person has one
     * alarm too many, and never none. */
    fun changeAlarm(oldHour: Int, oldMinute: Int, hour: Int, minute: Int): String? =
        setAlarm(hour, minute, "") ?: cancelAlarmAt(oldHour, oldMinute)

    /* Android lets no other app stop a timer that still runs. This stops the
     * ones that ring, and shows the rest. */
    fun cancelTimer(): String? {
        // A clock app that can't do this still shows the timers.
        start(Intent(AlarmClock.ACTION_DISMISS_TIMER))
        return start(Intent(AlarmClock.ACTION_SHOW_TIMERS))
    }

    /* Set at once: the clock app does not come to the front. */
    private fun set(intent: Intent, label: String): String? {
        intent.putExtra(AlarmClock.EXTRA_SKIP_UI, true)
        if (label.isNotBlank()) intent.putExtra(AlarmClock.EXTRA_MESSAGE, label)
        return start(intent)
    }

    private fun start(intent: Intent): String? =
        try {
            activity.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            null
        } catch (e: ActivityNotFoundException) {
            "missing"
        } catch (e: SecurityException) {
            "refused"
        }
}
