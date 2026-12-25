package io.github.kevin_the_llm.kevin

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Process
import android.util.Log

/* Listens to the microphone on its own thread and calls [onHeard] there when
 * someone says "Hey Kevin". The sound stays in memory for about a second,
 * for the model, and goes nowhere else. */
class WakeWordListener(context: Context, private val onHeard: () -> Unit) {
    private val model = WakeWordModel(context)

    @Volatile
    private var isRunning = false

    @Volatile
    private var isRecording = false

    @Volatile
    private var hasSound = false

    @Volatile
    private var closestMatch = 0f

    fun start() {
        isRunning = true
        Thread({ listenUntilStopped() }, "kevin-wake-word").start()
    }

    /* Returns at once. The thread lets go of the microphone within one read. */
    fun stop() {
        isRunning = false
    }

    /* What happened since the last call. The settings page shows it, so a
     * person can see why Kevin does not answer. */
    fun report(): Map<String, Any> {
        val report = mapOf(
            "isListening" to isRecording,
            "hasSound" to hasSound,
            "closestMatch" to closestMatch.toDouble(),
            "sureEnough" to WakeWordTrigger.SURE_ENOUGH.toDouble())
        hasSound = false
        closestMatch = 0f
        return report
    }

    private fun listenUntilStopped() {
        Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
        while (isRunning) {
            try {
                listenOnce()
            } catch (e: Exception) {
                Log.w(TAG, "The microphone stopped", e)
            }
            // Another app or a restart of the sound system can take the
            // microphone away. Try again, but not in a tight loop.
            if (isRunning) Thread.sleep(RETRY_MS)
        }
        model.close()
    }

    /* Listens until stop(), or until the microphone gives an error. */
    private fun listenOnce() {
        val microphone = openMicrophone()
        try {
            microphone.startRecording()
            isRecording = microphone.recordingState == AudioRecord.RECORDSTATE_RECORDING
            model.forget()
            val features = SoundFeatures()
            val window = ShortArray(SoundFeatures.WINDOW)
            while (isRunning && readNextStep(microphone, window)) {
                val isHeard = model.hears(features.next(window))
                closestMatch = maxOf(closestMatch, model.match)
                // Android gives only zeros while another app has the microphone.
                if (window.any { it != SILENCE }) hasSound = true
                if (isHeard && isRunning) onHeard()
            }
        } finally {
            isRecording = false
            microphone.release()
        }
    }

    // KevinVoiceService checks the permission before it makes a listener.
    @SuppressLint("MissingPermission")
    private fun openMicrophone(): AudioRecord {
        val smallest = AudioRecord.getMinBufferSize(
            SoundFeatures.RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        // Half a second, so a short pause of this thread loses no sound.
        val bytes = maxOf(smallest, SoundFeatures.RATE)
        return AudioRecord(
            MediaRecorder.AudioSource.VOICE_RECOGNITION, SoundFeatures.RATE,
            AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, bytes)
    }

    /* Moves the window on by one step. False when the microphone failed. */
    private fun readNextStep(microphone: AudioRecord, window: ShortArray): Boolean {
        val kept = window.size - SoundFeatures.STEP
        window.copyInto(window, 0, SoundFeatures.STEP, window.size)
        var read = 0
        while (read < SoundFeatures.STEP) {
            val count = microphone.read(window, kept + read, SoundFeatures.STEP - read)
            if (count <= 0) return false
            read += count
        }
        return true
    }

    private companion object {
        const val TAG = "WakeWordListener"
        const val RETRY_MS = 5000L
        const val SILENCE: Short = 0
    }
}
