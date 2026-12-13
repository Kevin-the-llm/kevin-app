package io.github.kevin_the_llm.kevin

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/* The Kevin app itself. What it can do on the phone is in KevinActivity.
 *
 * It also takes the "type" tap of a home screen widget (KevinWidget.kt):
 * the app keeps it until the home screen asks for it ("takeType"), and
 * tells the home screen ("type") when the app was already open. The home
 * screen then opens a new chat (lib/widget_taps.dart).
 *
 * Setup asks it for the certificate authorities the person added to the
 * phone ("certificates", PhoneCertificates.kt). */
class MainActivity : KevinActivity() {
    private var typeWaiting = false
    private var widgetChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Not again when Android makes the window again after it closed the
        // app, or when the person opens it from the recent apps: Android
        // then gives the old intent again, and that tap was used already.
        val fromRecents = ((intent?.flags ?: 0) and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (savedInstanceState == null && !fromRecents) {
            typeWaiting = intent?.action == KevinWidget.TYPE
        }
        super.onCreate(savedInstanceState)
        KevinWidget.refresh(this)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        widgetChannel = MethodChannel(engine.dartExecutor.binaryMessenger, "io.github.kevin_the_llm.kevin/widget")
            .also {
                it.setMethodCallHandler { call, result ->
                    when (call.method) {
                        "takeType" -> {
                            result.success(typeWaiting)
                            typeWaiting = false
                        }
                        "setMic" -> {
                            KevinWidget.setMic(this, call.argument<Boolean>("on") ?: true)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "io.github.kevin_the_llm.kevin/certificates")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "added" -> {
                        try {
                            result.success(PhoneCertificates.added())
                        } catch (e: Exception) {
                            result.error("unreadable", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == KevinWidget.TYPE) {
            typeWaiting = true
            widgetChannel?.invokeMethod("type", null)
        }
    }
}
