package io.github.kevin_the_llm.kevin

import android.os.Bundle
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode

/* Kevin as the phone's assistant. The phone opens this window when the
 * person holds the power button (or uses the corner swipe), after they chose
 * Kevin as the "digital assistant app" in the settings of the phone.
 *
 * The window is see-through: the app that is open stays visible, and Kevin's
 * panel comes up over it (lib/voice.dart, panel mode). It also shows over
 * the lock screen; what Kevin may answer there is decided in the panel. */
class AssistActivity : KevinActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        setShowWhenLocked(true)
        super.onCreate(savedInstanceState)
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
        if (!unlocking && !isChangingConfigurations) finish()
    }
}
