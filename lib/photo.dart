// Photos for Kevin to look at, and maybe change: from the camera or from
// the phone's photo picker, which can give several at once. Android does the taking and the picking
// (KevinActivity.kt) and gives back a small JPEG, at most 2048 pixels on its
// long side, with no EXIF data: the place where it was taken stays on the
// phone. The photo goes only to the home server.
import 'package:flutter/services.dart';

const _phone = MethodChannel('io.github.kevin_the_llm.kevin/music');

/// A photo that is ready to send.
class Photo {
  Photo(this.bytes, this.width, this.height);
  final Uint8List bytes;
  final int width;
  final int height;
}

/// Why no photo came back, in words for the person. Null: they stopped.
class PhotoProblem implements Exception {
  PhotoProblem(this.message);
  final String message;
}

/// The most photos that go with one message. Android's picker stops at the
/// same number (KevinActivity.kt).
const maxPhotos = 10;

/// [camera]: take one new photo; else pick one or more from the gallery.
/// Empty when the person stopped.
Future<List<Photo>> getPhotos({required bool camera}) async {
  final Object? out;
  try {
    out = await _phone.invokeMethod<Object>('photo', {
      'from': camera ? 'camera' : 'gallery',
    });
  } on PlatformException {
    throw PhotoProblem('The photo could not be opened.');
  } on MissingPluginException {
    throw PhotoProblem('Photos work only on the phone.');
  }
  return photosFrom(out, camera: camera);
}

/// The answer from Android as photos: the picker answers
/// `{'photos': [photo, ...]}`, the camera one photo. Kept apart for the tests.
List<Photo> photosFrom(Object? out, {bool camera = false}) {
  if (out is Map && out['photos'] is List) {
    final list = out['photos'] as List;
    if (list.isEmpty) throw PhotoProblem('The photo could not be opened.');
    return [for (final p in list) photoFrom(p, camera: camera)!];
  }
  final one = photoFrom(out, camera: camera);
  return one == null ? const [] : [one];
}

/// The answer from Android as a [Photo]. Kept apart for the tests.
Photo? photoFrom(Object? out, {bool camera = false}) {
  if (out == null) return null;
  if (out is! Map) throw PhotoProblem('The photo could not be opened.');
  if (out['error'] == 'missing') {
    throw PhotoProblem(
      camera
          ? 'This phone has no camera app.'
          : 'This phone has no app to pick a photo.',
    );
  }
  if (out['error'] == 'refused') {
    throw PhotoProblem(
      'Allow the camera for Kevin in the settings of the phone.',
    );
  }
  final bytes = out['bytes'];
  final w = out['width'];
  final h = out['height'];
  if (bytes is! Uint8List || bytes.isEmpty || w is! int || h is! int) {
    throw PhotoProblem('The photo could not be opened.');
  }
  return Photo(bytes, w, h);
}
