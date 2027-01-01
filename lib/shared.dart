// What another app sends to Kevin with the Share menu: a link, words, photos
// or files. MainActivity keeps it, and the home screen takes it here and opens
// a new chat with it. Nothing is sent to Kevin before the person taps Send.
import 'package:flutter/services.dart';

import 'document.dart';
import 'link.dart';

class SharedContent {
  const SharedContent({this.text = '', this.files = const PickedFiles()});
  final String text;
  final PickedFiles files;
}

class ShareMenu {
  static const _channel = MethodChannel('io.github.kevin_the_llm.kevin/shared');

  /// Calls [onShared] for what opened the app, and for each new one that comes
  /// while the app is open. Only one listener at a time.
  static Future<void> listen(void Function(SharedContent) onShared) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') await _take(onShared);
    });
    await _take(onShared);
  }

  static void stop() => _channel.setMethodCallHandler(null);

  static Future<void> _take(void Function(SharedContent) onShared) async {
    final Object? answer;
    try {
      answer = await _channel.invokeMethod<Object>('takeShared');
    } on MissingPluginException {
      // Tests, and the assistant panel: nothing is shared with those.
      return;
    } on PlatformException {
      return;
    }
    if (answer is! Map) return;
    final text = answer['text'];
    onShared(
      SharedContent(
        text: text is String ? text.trim() : '',
        files: filesFrom(answer['files']),
      ),
    );
  }
}

/// A link alone asks nothing, so Kevin is asked what the page says. Other
/// words stay as they are.
String askAboutLinkAlone(String words) {
  final isOneWord = !words.contains(RegExp(r'\s'));
  if (!isOneWord || webAddress(words) == null) return words;
  return 'What does this page say? $words';
}
