// Opens a place in Kevin Maps or Google Maps on this phone, or calls it.
import 'package:flutter/services.dart';

import 'music.dart';
import 'place_card.dart';

const _channel = MethodChannel('io.github.kevin_the_llm.kevin/music');

/// Shows the place in a maps app. Returns words for the person when it did
/// not work, or null. Tests put a fake here.
Future<String?> Function(PlaceCard) openOnMap = _openOnDevice;

/// Opens the phone app with the place's number. The person starts the call.
/// Tests put a fake here.
Future<String?> Function(PlaceCard) callPlace = _callOnDevice;

/// Starts the directions to the place in a maps app. Its position is exact,
/// where the maps app could find another place for the name.
Future<String?> startDirections(PlaceCard card) => runMusic(
  MusicStep(
    'navigate',
    '${card.point.latitude},${card.point.longitude}',
    'driving',
  ),
);

Future<String?> _openOnDevice(PlaceCard card) => _open('showPlace', {
  'latitude': card.point.latitude,
  'longitude': card.point.longitude,
  'name': card.name,
}, 'No maps app is on this device.');

Future<String?> _callOnDevice(PlaceCard card) =>
    _open('call', {'number': card.phone}, 'This device cannot call.');

Future<String?> _open(
  String method,
  Map<String, Object> values,
  String missing,
) async {
  try {
    final problem = await _channel.invokeMethod<String>(method, values);
    return problem == null ? null : missing;
  } on PlatformException {
    return missing;
  } on MissingPluginException {
    return missing;
  }
}
