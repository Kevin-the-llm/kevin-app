package io.github.kevin_the_llm.kevin

import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import com.google.ai.edge.litertlm.Message
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/* The Kevin app itself. What it can do on the phone is in KevinActivity.
 *
 * It also takes the "type" tap of a home screen widget (KevinWidget.kt):
 * the app keeps it until the home screen asks for it ("takeType"), and
 * tells the home screen ("type") when the app was already open. The home
 * screen then opens a new chat (lib/widget_taps.dart).
 *
 * It is also in the Share menu of other apps. What they share waits in the same
 * way ("takeShared" and "shared"), and goes into a new chat (lib/shared.dart).
 *
 * The settings page sets the wake word through it ("wake_word", WakeWord.kt).
 *
 * The settings page also turns offline Kevin on and off through it
 * ("offline_model", OfflineModel.kt), and a chat gets the answers of the
 * model on the phone (OfflineKevin.kt).
 *
 * Setup asks it for the certificate authorities the person added to the
 * phone ("certificates", PhoneCertificates.kt). */
class MainActivity : KevinActivity() {
    private var typeWaiting = false
    private var widgetChannel: MethodChannel? = null
    private var sharedWaiting: Intent? = null
    private var sharedChannel: MethodChannel? = null
    private var offlineChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Not again when Android makes the window again after it closed the
        // app, or when the person opens it from the recent apps: Android
        // then gives the old intent again, and that tap was used already.
        val fromRecents = ((intent?.flags ?: 0) and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (savedInstanceState == null && !fromRecents) {
            typeWaiting = intent?.action == KevinWidget.TYPE
            if (isShared(intent)) sharedWaiting = intent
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
        sharedChannel = MethodChannel(engine.dartExecutor.binaryMessenger, "io.github.kevin_the_llm.kevin/shared")
            .also {
                it.setMethodCallHandler { call, result ->
                    if (call.method == "takeShared") takeShared(result) else result.notImplemented()
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "io.github.kevin_the_llm.kevin/wake_word")
            .setMethodCallHandler { call, result -> wakeWord(call, result) }
        offlineChannel = MethodChannel(engine.dartExecutor.binaryMessenger, "io.github.kevin_the_llm.kevin/offline_model")
            .also { it.setMethodCallHandler { call, result -> offlineModel(call, result) } }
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

    /* The "Hey Kevin" choice on the settings page (lib/wake_word.dart). */
    private fun wakeWord(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "mode" -> result.success(WakeWord.mode(this))
            "setMode" -> result.success(WakeWord.setMode(this, call.argument<String>("mode") ?: ""))
            "isSupported" -> result.success(WakeWord.isSupported(this))
            "isAssistant" -> result.success(WakeWord.isAssistant(this))
            "chooseAssistant" -> result.success(openAssistantSettings())
            "report" -> result.success(WakeWord.service?.report())
            "talkStarted" -> {
                WakeWord.talkStarted(TALK)
                result.success(null)
            }
            "talkEnded" -> {
                WakeWord.talkEnded(TALK)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /* Offline Kevin: his switch and his answers (lib/offline_model.dart). */
    private fun offlineModel(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(OfflineModel.isSupported(this))
            "status" -> result.success(OfflineModel.status(this))
            "start" -> result.success(
                OfflineModel.start(this, call.argument<Boolean>("mayUseMobileData") ?: false))
            "turnOff" -> {
                OfflineModel.turnOff(this)
                result.success(null)
            }
            "answer" -> answerOffline(call, result)
            "cancelAnswer" -> {
                OfflineKevin.cancel()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /* Sends each new piece of the answer as "piece". The call itself answers at
     * the end: true for a whole answer. */
    private fun answerOffline(call: MethodCall, result: MethodChannel.Result) {
        val history = mutableListOf<Message>()
        for (earlier in call.argument<List<Map<String, Any>>>("history") ?: emptyList()) {
            val text = earlier["text"] as String
            val message = if (earlier["fromUser"] == true) Message.user(text) else Message.model(text)
            history.add(message)
        }
        OfflineKevin.answer(
            context = this,
            instruction = call.argument<String>("instruction") ?: "",
            history = history,
            question = call.argument<String>("question") ?: "",
            onPiece = { piece -> offlineChannel?.invokeMethod("piece", piece) },
            onEnd = { isWhole -> result.success(isWhole) },
        )
    }

    /* The phone's page to choose the assistant. False when it has none. */
    private fun openAssistantSettings(): Boolean = try {
        startActivity(Intent(Settings.ACTION_VOICE_INPUT_SETTINGS))
        true
    } catch (e: ActivityNotFoundException) {
        false
    }

    private fun isShared(intent: Intent?): Boolean =
        intent?.action == Intent.ACTION_SEND || intent?.action == Intent.ACTION_SEND_MULTIPLE

    /* What another app shared, once, or null when nothing waits. */
    private fun takeShared(result: MethodChannel.Result) {
        val shared = sharedWaiting
        sharedWaiting = null
        if (shared == null) {
            result.success(null)
            return
        }
        thread {
            val content = phoneFiles.readShared(shared)
            runOnUiThread { result.success(content) }
        }
    }

    /* A closed window never says that its talk ended. */
    override fun onDestroy() {
        WakeWord.talkEnded(TALK)
        OfflineKevin.cancel()
        super.onDestroy()
    }

    private companion object {
        const val TALK = "app"
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == KevinWidget.TYPE) {
            typeWaiting = true
            widgetChannel?.invokeMethod("type", null)
        }
        if (isShared(intent)) {
            sharedWaiting = intent
            sharedChannel?.invokeMethod("shared", null)
        }
    }
}
