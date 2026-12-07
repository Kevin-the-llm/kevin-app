// The "type" tap of Kevin's home screen widgets
// (android/.../KevinWidget.kt). MainActivity keeps the tap; the home screen
// takes it here and opens a new chat.
import 'package:flutter/services.dart';

class WidgetTaps {
  static const _channel = MethodChannel('io.github.kevin_the_llm.kevin/widget');

  /// Calls [onType] for a "type" tap: one that opened the app, and each one
  /// that comes while the app is open. Only one listener at a time.
  static Future<void> listen(VoidCallback onType) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'type') await _take(onType);
    });
    await _take(onType);
  }

  static void stop() => _channel.setMethodCallHandler(null);

  /// Tells the home screen widgets whether the microphone is on: off hides
  /// their talk button. Only the main app window has this channel.
  static Future<void> setMic(bool on) async {
    try {
      await _channel.invokeMethod<void>('setMic', {'on': on});
    } on MissingPluginException {
      // Tests, and the assistant panel.
    } on PlatformException {
      // The widgets keep their last look until the next change.
    }
  }

  static Future<void> _take(VoidCallback onType) async {
    bool tapped;
    try {
      tapped = await _channel.invokeMethod<bool>('takeType') ?? false;
    } on MissingPluginException {
      // Tests, and the assistant panel: no widget taps there.
      tapped = false;
    } on PlatformException {
      tapped = false;
    }
    if (tapped) onType();
  }
}
