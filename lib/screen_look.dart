// What is on the phone's screen, for a question about it in the assistant
// panel (voice.dart). Android makes the picture when the person opens Kevin
// over another app (KevinVoiceService.kt). It stays in the phone's memory. It
// goes to the home server, like a photo, only when the person taps "Ask about
// screen" or asks about the screen in words.
import 'package:flutter/services.dart';

import 'photo.dart';

const _phone = MethodChannel('io.github.kevin_the_llm.kevin/screen');

/// The app under the panel. Null when Android gave no picture of it.
Future<Photo?> takeScreen() async {
  try {
    return photoFrom(await _phone.invokeMethod<Object>('take'));
  } on PhotoProblem {
    return null;
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

/// Words that need the screen. Only clear ones: "make my screen brighter" and
/// "put the weather on the screen" must not send a picture of it.
final _screenAsks = [
  RegExp(r"\bwhat('s| is| does| do| am| are)?\b.*\bon (my|the|this) screen\b"),
  RegExp(
    r'\b(see|look at|read|explain|summarize|translate) '
    r"(what's on |what is on )?(my|the|this) screen\b",
  ),
  RegExp(r'\b(about|does|is) (my|this) screen\b(?! time)'),
  RegExp(r'\bthis (web ?page|page|website|article|post)\b'),
];

/// True when [words] ask about what is on the screen.
bool asksAboutScreen(String words) {
  final plain = words.toLowerCase().replaceAll('’', "'");
  return _screenAsks.any((ask) => ask.hasMatch(plain));
}
