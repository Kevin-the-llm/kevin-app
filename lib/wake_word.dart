// "Hey Kevin": when this phone or tablet listens for its wake word. Android
// keeps the choice and does the listening (android/.../WakeWord.kt), because
// it must work while the app is closed.
import 'package:flutter/services.dart';

/// When Kevin listens for "Hey Kevin".
enum WakeWordMode {
  off('off'),
  whileCharging('charging'),
  always('always');

  const WakeWordMode(this.savedName);

  /// The word Android saves for it.
  final String savedName;
}

class WakeWord {
  static const _channel = MethodChannel(
    'io.github.kevin_the_llm.kevin/wake_word',
  );

  static Future<WakeWordMode> mode() async {
    final saved = await _ask<String>('mode');
    for (final mode in WakeWordMode.values) {
      if (mode.savedName == saved) return mode;
    }
    return WakeWordMode.off;
  }

  /// False when Android did not take the choice.
  static Future<bool> setMode(WakeWordMode mode) async =>
      await _ask<bool>('setMode', {'mode': mode.savedName}) ?? false;

  /// False before Android 12: the settings page then hides the choice.
  static Future<bool> isSupported() async =>
      await _ask<bool>('isSupported') ?? false;

  /// True when Kevin is the assistant and Android runs his listening service.
  static Future<bool> isAssistant() async =>
      await _ask<bool>('isAssistant') ?? false;

  /// Opens the phone's page to choose the assistant. False without one.
  static Future<bool> chooseAssistant() async =>
      await _ask<bool>('chooseAssistant') ?? false;

  /// A spoken talk uses the microphone, so the wake word waits until it ends.
  static Future<void> talkStarted() => _ask<void>('talkStarted');
  static Future<void> talkEnded() => _ask<void>('talkEnded');

  static Future<T?> _ask<T>(
    String method, [
    Map<String, String>? values,
  ]) async {
    try {
      return await _channel.invokeMethod<T>(method, values);
    } on MissingPluginException {
      // Tests, and the assistant panel: that window tells Android itself.
      return null;
    } on PlatformException {
      return null;
    }
  }
}
