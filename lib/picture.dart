// One picture, full screen: look closer, save it to the phone, or share it.
//
// The picture is read from the chat server one time, as bytes. The same bytes
// are shown, saved and shared, so what a person saves is what they looked at.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';

/// What the phone does with a picture. Tests put their own functions here:
/// a test has no gallery and no share sheet.
class PictureDevice {
  static Future<void> Function(Uint8List bytes, String name) save = _save;
  static Future<void> Function(Uint8List bytes, String name, String mime)
  share = _share;

  static Future<void> _save(Uint8List bytes, String name) async {
    if (!await Gal.hasPermission()) await Gal.requestPermission();
    await Gal.putImageBytes(bytes, name: name);
  }

  static Future<void> _share(Uint8List bytes, String name, String mime) =>
      SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: mime, name: name)],
          fileNameOverrides: [name],
        ),
      );
}

/// PNG files start with these bytes; everything else here is a JPEG.
bool isPng(Uint8List b) =>
    b.length > 3 &&
    b[0] == 0x89 &&
    b[1] == 0x50 &&
    b[2] == 0x4E &&
    b[3] == 0x47;

/// "kevin-20261114-193005" plus the right ending.
String pictureName(Uint8List bytes, DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'kevin-${now.year}${two(now.month)}${two(now.day)}-'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}'
      '.${isPng(bytes) ? 'png' : 'jpg'}';
}

class PictureScreen extends StatefulWidget {
  const PictureScreen({
    super.key,
    required Api this.api,
    required String this.path,
  }) : given = null;

  /// A picture already loaded, e.g. a file of a saved email (source.dart).
  const PictureScreen.bytes({super.key, required Uint8List bytes})
    : api = null,
      path = null,
      given = bytes;
  final Api? api;

  /// The picture's address on the chat server, like "/images/...".
  final String? path;
  final Uint8List? given;
  @override
  State<PictureScreen> createState() => _PictureState();
}

class _PictureState extends State<PictureScreen> {
  Uint8List? bytes;
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.given != null) {
      bytes = widget.given;
      return;
    }
    try {
      final b = await widget.api!.picture(widget.path!);
      if (mounted) setState(() => bytes = b);
    } catch (_) {
      if (mounted) setState(() => error = 'The picture could not be loaded.');
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _do(
    Future<void> Function(Uint8List b, String name) action,
    String? done,
    String failed,
  ) async {
    final b = bytes;
    if (b == null || busy) return;
    setState(() => busy = true);
    try {
      await action(b, pictureName(b, DateTime.now()));
      if (mounted && done != null) _say(done);
    } catch (_) {
      if (mounted) _say(failed);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = bytes != null && !busy;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        actions: [
          IconButton(
            tooltip: 'Save',
            icon: const Icon(Icons.download),
            onPressed: ready
                ? () => _do(
                    PictureDevice.save,
                    'Saved to your pictures',
                    'The picture could not be saved.',
                  )
                : null,
          ),
          IconButton(
            tooltip: 'Share',
            icon: const Icon(Icons.share),
            onPressed: ready
                ? () => _do(
                    (b, name) => PictureDevice.share(
                      b,
                      name,
                      isPng(b) ? 'image/png' : 'image/jpeg',
                    ),
                    null,
                    'The picture could not be shared.',
                  )
                : null,
          ),
        ],
      ),
      body: Center(
        child: error != null
            ? Text(error!, style: const TextStyle(color: Colors.white))
            : bytes == null
            ? const CircularProgressIndicator()
            : InteractiveViewer(
                maxScale: 6,
                child: Image.memory(
                  bytes!,
                  errorBuilder: (_, _, _) => const Text(
                    'The picture could not be shown.',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Save or share a picture straight from the chat, without opening it.
Future<void> pictureAction(
  BuildContext context,
  Api api,
  String path, {
  required bool share,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
  try {
    final b = await api.picture(path);
    final name = pictureName(b, DateTime.now());
    if (share) {
      await PictureDevice.share(b, name, isPng(b) ? 'image/png' : 'image/jpeg');
    } else {
      await PictureDevice.save(b, name);
      say('Saved to your pictures');
    }
  } catch (_) {
    say(
      share
          ? 'The picture could not be shared.'
          : 'The picture could not be saved.',
    );
  }
}
