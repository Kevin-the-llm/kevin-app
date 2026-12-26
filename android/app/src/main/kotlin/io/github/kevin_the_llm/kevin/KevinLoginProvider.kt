package io.github.kevin_the_llm.kevin

import android.content.Context
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.github.kevin_the_llm.sharedlogin.LoginProvider

/* Lets the other Kevin apps on this phone use this app's login. When Kevin is
 * open, its own Dart code answers. Else this starts lendLogin() in
 * lib/shared_login.dart, which has no screen. */
class KevinLoginProvider : LoginProvider() {
    private var engine: FlutterEngine? = null

    override fun startEngine(context: Context) {
        if (engine != null) return
        val newEngine = FlutterEngine(context.applicationContext)
        val appBundle = FlutterInjector.instance().flutterLoader().findAppBundlePath()
        newEngine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(appBundle, "package:kevin/shared_login.dart", "lendLogin"))
        engine = newEngine
    }
}
