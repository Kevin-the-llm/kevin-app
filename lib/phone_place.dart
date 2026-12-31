// Where this phone is, for the route on a place card. The app asks Android
// for it only while a card is on the screen. It goes to Kevin Maps on the
// home server, never to Kevin or the chat.
import 'package:flutter/services.dart';

import 'place_card.dart';

const _channel = MethodChannel('io.github.kevin_the_llm.kevin/music');

/// Why there is no position.
enum NoPlace {
  /// The person was not asked yet.
  notAsked,
  refused,

  /// Location is switched off for the whole phone.
  off,
  unknown,
}

class PhonePlaceError implements Exception {
  const PhonePlaceError(this.why);
  final NoPlace why;
}

/// The position of this phone. [mayAsk]: Android may show its question. Throws
/// [PhonePlaceError] without one. Tests put a fake here.
Future<MapPoint> Function({required bool mayAsk}) findPhone = _onDevice;

Future<MapPoint> _onDevice({required bool mayAsk}) async {
  Object? answer;
  try {
    answer = await _channel.invokeMethod<Object>('position', {
      'mayAsk': mayAsk,
    });
  } on PlatformException {
    throw const PhonePlaceError(NoPlace.unknown);
  } on MissingPluginException {
    throw const PhonePlaceError(NoPlace.unknown);
  }
  final point = MapPoint.from(answer);
  if (point != null) return point;
  final word = answer is Map ? answer['error'] : null;
  throw PhonePlaceError(switch (word) {
    'not_asked' => NoPlace.notAsked,
    'refused' => NoPlace.refused,
    'off' => NoPlace.off,
    _ => NoPlace.unknown,
  });
}
