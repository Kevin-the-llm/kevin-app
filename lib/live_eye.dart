// The live camera in the spoken talk (voice.dart). The person turns it on,
// and then each sentence they say goes to Kevin with one frame: what the
// camera sees at the end of the sentence. So Kevin can answer "what is this?"
//
// A frame is made small and new on the phone (KevinActivity.kt "frame"): at
// most 768 pixels on its long side, with no EXIF data. It goes to the home
// server only, like a photo, and is kept like one.
import 'dart:async';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'photo.dart';

const _phone = MethodChannel('io.github.kevin_the_llm.kevin/music');

/// What the talk needs from a camera. A test puts a fake one here.
abstract class LiveEye {
  /// Turns the camera on. Null when it works, else the words for the person.
  Future<String?> start();

  /// The live picture for the screen. Only while the camera is on.
  Widget view();

  /// True while the camera is on.
  bool get on;

  /// Changes to the other camera (back or front), when the phone has two.
  /// Null when it works. Else the words for the person: then the camera
  /// that was on before is on again, or, if that fails too, none is ([on]).
  Future<String?> flip();

  /// What the camera sees now, as a small photo. Null when there is none.
  Future<Photo?> frame();

  Future<void> stop();
}

class PhoneEye implements LiveEye {
  CameraController? _camera;
  List<CameraDescription> _all = const [];
  int _at = 0;

  @override
  Future<String?> start() async {
    try {
      _all = await availableCameras();
    } on CameraException {
      return 'I cannot use the camera.';
    }
    if (_all.isEmpty) return 'This phone has no camera.';
    // The back camera first: the person shows Kevin a thing.
    final back = _all.indexWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
    );
    _at = back < 0 ? 0 : back;
    return _open();
  }

  Future<String?> _open() async {
    final camera = CameraController(
      _all[_at],
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
    try {
      await camera.initialize();
    } on CameraException catch (e) {
      await camera.dispose();
      return e.code.contains('Denied')
          ? 'Allow the camera for Kevin in the settings of the phone.'
          : 'I cannot use the camera.';
    }
    _camera = camera;
    return null;
  }

  @override
  bool get on => _camera?.value.isInitialized ?? false;

  @override
  Widget view() {
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized) {
      return const SizedBox.shrink();
    }
    return CameraPreview(camera);
  }

  @override
  Future<String?> flip() async {
    if (_all.length < 2) return null;
    final was = _at;
    await stop();
    _at = (_at + 1) % _all.length;
    final no = await _open();
    if (no == null) return null;
    _at = was;
    return await _open() ?? 'I cannot use the other camera.';
  }

  @override
  Future<Photo?> frame() async {
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized) return null;
    try {
      final file = await camera.takePicture();
      final out = await _phone.invokeMethod<Object>('frame', {
        'path': file.path,
      });
      return photoFrom(out);
    } on CameraException {
      return null;
    } on PlatformException {
      return null;
    } on PhotoProblem {
      return null;
    }
  }

  @override
  Future<void> stop() async {
    final camera = _camera;
    _camera = null;
    await camera?.dispose();
  }
}
