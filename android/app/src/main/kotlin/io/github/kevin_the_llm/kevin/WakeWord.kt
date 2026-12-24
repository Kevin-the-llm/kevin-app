package io.github.kevin_the_llm.kevin

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.BatteryManager
import android.service.voice.VoiceInteractionService
import android.content.ComponentName

/* When Kevin listens for "Hey Kevin": the choice on the settings page, and
 * the reasons to stop for a while. KevinVoiceService does the listening. */
object WakeWord {
    const val OFF = "off"
    const val WHILE_CHARGING = "charging"
    const val ALWAYS = "always"

    private const val PREFERENCES = "kevin_wake_word"
    private const val MODE = "mode"

    /* The service that listens. Null while Kevin is not the assistant. */
    var service: KevinVoiceService? = null

    /* The windows of the app that use the microphone now. */
    private val talks = mutableSetOf<String>()

    fun mode(context: Context): String =
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE).getString(MODE, OFF) ?: OFF

    /* Saves the choice. False for a mode this app does not know. */
    fun setMode(context: Context, mode: String): Boolean {
        if (mode != OFF && mode != WHILE_CHARGING && mode != ALWAYS) return false
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
            .edit().putString(MODE, mode).apply()
        service?.startOrStopListening()
        return true
    }

    /* A talk with Kevin has the microphone, so the wake word waits. */
    fun talkStarted(window: String) {
        talks.add(window)
        service?.startOrStopListening()
    }

    fun talkEnded(window: String) {
        talks.remove(window)
        service?.startOrStopListening()
    }

    fun isSupported(context: Context): Boolean =
        context.resources.getBoolean(R.bool.has_voice_service)

    /* Android starts the service only for the chosen assistant. */
    fun isAssistant(context: Context): Boolean = VoiceInteractionService.isActiveService(
        context, ComponentName(context, KevinVoiceService::class.java))

    fun shouldListen(context: Context, plugged: Boolean): Boolean {
        if (talks.isNotEmpty()) return false
        if (!KevinWidget.micOn(context)) return false
        val allowed = context.checkSelfPermission(Manifest.permission.RECORD_AUDIO)
        if (allowed != PackageManager.PERMISSION_GRANTED) return false
        return when (mode(context)) {
            ALWAYS -> true
            WHILE_CHARGING -> plugged
            else -> false
        }
    }

    /* On a charger or a dock, from the ACTION_BATTERY_CHANGED intent. Not
     * "is charging": a full or a limited battery on the dock is not. */
    fun isPlugged(battery: Intent?): Boolean {
        val source = battery?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
        return source != 0
    }
}
