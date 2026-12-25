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

/// What the wake word heard since the last look at it.
class WakeWordReport {
  const WakeWordReport({
    required this.isListening,
    required this.hasSound,
    required this.closestMatch,
    required this.sureEnough,
  });

  final bool isListening;

  /// False when Android gives no sound: another app has the microphone.
  final bool hasSound;

  /// How close it came to "Hey Kevin", from 0 to 1.
  final double closestMatch;

  /// The match from which Kevin answers.
  final double sureEnough;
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

  /// Null while Kevin does not listen for his name.
  static Future<WakeWordReport?> report() async {
    final report = await _ask<Map<Object?, Object?>>('report');
    if (report == null) return null;
    return WakeWordReport(
      isListening: report['isListening'] == true,
      hasSound: report['hasSound'] == true,
      closestMatch: report['closestMatch'] as double? ?? 0,
      sureEnough: report['sureEnough'] as double? ?? 1,
    );
  }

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
