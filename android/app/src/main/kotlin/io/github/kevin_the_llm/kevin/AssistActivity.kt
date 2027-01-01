package io.github.kevin_the_llm.kevin

import android.os.Bundle
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/* Kevin as the phone's assistant. The phone opens this window when the
 * person holds the power button (or uses the corner swipe), after they chose
 * Kevin as the "digital assistant app" in the settings of the phone. "Hey
 * Kevin" opens it too (KevinVoiceService.kt).
 *
 * The window is see-through: the app that is open stays visible, and Kevin's
 * panel comes up over it (lib/voice.dart, panel mode). It also shows over
 * the lock screen; what Kevin may answer there is decided in the panel. */
class AssistActivity : KevinActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        setShowWhenLocked(true)
        // "Hey Kevin" also works while the screen is off.
        if (intent.getBooleanExtra(WAKE_SCREEN, false)) setTurnScreenOn(true)
        super.onCreate(savedInstanceState)
        openPanel = this
    }

    override fun onDestroy() {
        // An old panel can end after a new one opened with its own picture.
        if (openPanel === this) {
            openPanel = null
            ScreenPicture.forget()
        }
        super.onDestroy()
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "io.github.kevin_the_llm.kevin/screen")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "take" -> takeScreen(result)
                    else -> result.notImplemented()
                }
            }
    }

    /* The app under the panel as a small photo, or null when there is no
     * picture of it. */
    private fun takeScreen(result: MethodChannel.Result) {
        if (!intent.getBooleanExtra(HAS_SCREEN, false)) {
            result.success(null)
            return
        }
        ScreenPicture.take { picture ->
            if (picture == null) {
                result.success(null)
                return@take
            }
            thread {
                val photo = asPhoto(shrink(picture, MAX_SIDE))
                runOnUiThread { result.success(photo) }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        WakeWord.talkStarted(TALK)
    }

    override fun getInitialRoute(): String = "/assist"

    override fun getBackgroundMode(): BackgroundMode = BackgroundMode.transparent

    override fun onResume() {
        super.onResume()
        unlocking = false
    }

    /* The person went to another app: the panel does not stay open behind
     * it with the microphone on. Not while they unlock the phone for it. */
    override fun onStop() {
        super.onStop()
        WakeWord.talkEnded(TALK)
        if (!unlocking && !isChangingConfigurations) finish()
    }

    companion object {
        /* True in the intent when "Hey Kevin" opened the panel. */
        const val WAKE_SCREEN = "wake_screen"

        /* True in the intent when a picture of the screen comes with it. */
        const val HAS_SCREEN = "has_screen"

        private const val TALK = "panel"

        private var openPanel: AssistActivity? = null

        fun isOpen(): Boolean = openPanel?.isFinishing == false
    }
}
