// The language model on the phone, for answers without a connection. Android
// downloads it, checks it and keeps it (android/.../OfflineModel.kt), and runs
// it (android/.../OfflineKevin.kt).
import 'package:flutter/services.dart';

import 'api.dart';

enum OfflineModelState { off, waiting, downloading, checking, ready, failed }

class OfflineModelStatus {
  const OfflineModelStatus(
    this.state, {
    this.reason = '',
    this.doneBytes = 0,
    this.sizeBytes = 0,
    this.spaceBytes = 0,
  });

  final OfflineModelState state;

  /// While it waits: "wifi" or "connection". After it failed: "space" or
  /// "stopped".
  final String reason;
  final int doneBytes;

  /// How big the download is.
  final int sizeBytes;

  /// What the model takes on the phone, with the file it makes for itself.
  final int spaceBytes;

  /// True while the state can change without a tap.
  bool get isMoving =>
      state == OfflineModelState.waiting ||
      state == OfflineModelState.downloading ||
      state == OfflineModelState.checking;
}

class OfflineModel {
  static const _channel = MethodChannel(
    'io.github.kevin_the_llm.kevin/offline_model',
  );

  /// False on a phone with too little memory, or before Android 11.
  static Future<bool> isSupported() async =>
      await _ask<bool>('isSupported') ?? false;

  static Future<OfflineModelStatus> status() async {
    final status = await _ask<Map<Object?, Object?>>('status');
    for (final state in OfflineModelState.values) {
      if (state.name == status?['state']) {
        return OfflineModelStatus(
          state,
          reason: status?['reason'] as String? ?? '',
          doneBytes: status?['doneBytes'] as int? ?? 0,
          sizeBytes: status?['sizeBytes'] as int? ?? 0,
          spaceBytes: status?['spaceBytes'] as int? ?? 0,
        );
      }
    }
    return const OfflineModelStatus(OfflineModelState.off);
  }

  /// Null when the download started, else "space" or "stopped".
  static Future<String?> start({required bool mayUseMobileData}) =>
      _ask<String>('start', {'mayUseMobileData': mayUseMobileData});

  /// Stops the download and deletes the model.
  static Future<void> turnOff() => _ask<void>('turnOff');

  /// Asks the model. [onPiece] gets the words as they come. True when the
  /// answer is whole, false when it broke off or was cancelled.
  static Future<bool> answer({
    required String instruction,
    required List<Message> history,
    required String question,
    required void Function(String piece) onPiece,
  }) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'piece') onPiece(call.arguments as String);
    });
    final isWhole = await _ask<bool>('answer', {
      'instruction': instruction,
      'history': [
        for (final message in history)
          {'fromUser': message.fromUser, 'text': message.text},
      ],
      'question': question,
    });
    return isWhole ?? false;
  }

  /// Stops the answer on its way, if there is one.
  static Future<void> cancelAnswer() => _ask<void>('cancelAnswer');

  static Future<T?> _ask<T>(
    String method, [
    Map<String, Object>? values,
  ]) async {
    try {
      return await _channel.invokeMethod<T>(method, values);
    } on MissingPluginException {
      // Tests, and the assistant panel: that window has no settings page.
      return null;
    }
  }
}
