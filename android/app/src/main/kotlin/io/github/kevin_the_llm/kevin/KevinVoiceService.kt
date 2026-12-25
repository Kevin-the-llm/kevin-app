package io.github.kevin_the_llm.kevin

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.voice.VoiceInteractionService
import android.service.voice.VoiceInteractionSession
import android.service.voice.VoiceInteractionSessionService
import android.speech.RecognitionService
import android.util.Log

/* Kevin as the phone's assistant service. Android keeps it running while
 * Kevin is the "digital assistant app", also on a locked phone, and lets it
 * use the microphone and open the panel from the background.
 *
 * It listens for "Hey Kevin" when the settings page says so (WakeWord.kt).
 * The sound is checked on the phone (WakeWordListener.kt) and never saved. */
class KevinVoiceService : VoiceInteractionService() {
    private val main = Handler(Looper.getMainLooper())
    private var listener: WakeWordListener? = null
    private var isReady = false
    private var isPlugged = false

    private val powerChanges = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            isPlugged = intent.action == Intent.ACTION_POWER_CONNECTED
            startOrStopListening()
        }
    }

    override fun onReady() {
        super.onReady()
        // Kevin does not read the screen, so Android need not collect it.
        setDisabledShowContext(
            VoiceInteractionSession.SHOW_WITH_ASSIST or VoiceInteractionSession.SHOW_WITH_SCREENSHOT)
        isPlugged = WakeWord.isPlugged(
            registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)))
        val filter = IntentFilter(Intent.ACTION_POWER_CONNECTED)
        filter.addAction(Intent.ACTION_POWER_DISCONNECTED)
        registerReceiver(powerChanges, filter)
        isReady = true
        WakeWord.service = this
        startOrStopListening()
    }

    /* Another app became the assistant, or another person's profile is on. */
    override fun onShutdown() {
        stopForGood()
        super.onShutdown()
    }

    override fun onDestroy() {
        stopForGood()
        super.onDestroy()
    }

    private fun stopForGood() {
        if (!isReady) return
        isReady = false
        unregisterReceiver(powerChanges)
        if (WakeWord.service === this) WakeWord.service = null
        stopListening()
    }

    /* Call it on the main thread after any change WakeWord looks at. */
    fun startOrStopListening() {
        if (!isReady || !WakeWord.shouldListen(this, isPlugged)) {
            stopListening()
            return
        }
        if (listener != null) return
        try {
            listener = WakeWordListener(this) { main.post { heardWakeWord() } }.also { it.start() }
        } catch (e: Exception) {
            Log.e(TAG, "The wake word model did not load", e)
        }
    }

    /* Null while Kevin does not listen for his name. */
    fun report(): Map<String, Any>? = listener?.report()

    private fun stopListening() {
        listener?.stop()
        listener = null
    }

    private fun heardWakeWord() {
        // The listener may have been stopped just after it heard the words.
        if (listener == null) return
        openPanel(this, wakeScreen = true)
    }

    /* The power button on a locked phone. */
    override fun onLaunchVoiceAssistFromKeyguard() = openPanel(this, wakeScreen = false)

    companion object {
        private const val TAG = "KevinVoiceService"

        fun openPanel(context: Context, wakeScreen: Boolean) {
            context.startActivity(Intent(context, AssistActivity::class.java)
                .putExtra(AssistActivity.WAKE_SCREEN, wakeScreen)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }
}

/* The power button and the corner swipe come here once Kevin has a voice
 * service. The panel is AssistActivity, so the session itself shows nothing. */
class KevinSessionService : VoiceInteractionSessionService() {
    override fun onNewSession(args: Bundle?): VoiceInteractionSession = KevinSession(this)
}

private class KevinSession(context: Context) : VoiceInteractionSession(context) {
    override fun onPrepareShow(args: Bundle?, showFlags: Int) {
        super.onPrepareShow(args, showFlags)
        setUiEnabled(false)
    }

    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
        KevinVoiceService.openPanel(context, wakeScreen = false)
        hide()
    }
}

/* Android takes an assistant only when it also names a speech recognizer.
 * Kevin's hearing is on the home server, so this one refuses every ask. It
 * has no intent filter: other apps must not find it for speech typing. */
class NoRecognitionService : RecognitionService() {
    override fun onStartListening(intent: Intent?, callback: Callback) {
        callback.error(android.speech.SpeechRecognizer.ERROR_CLIENT)
    }

    override fun onStopListening(callback: Callback) = Unit

    override fun onCancel(callback: Callback) = Unit
}
