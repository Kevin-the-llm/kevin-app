// One video clip, full screen: play it, save it to the phone, or share it.
//
// The clip is read from the server one time, as bytes, and kept as a file in
// the app's temporary folder. The player, the gallery and the share sheet all
// use that file. (The phone's own player cannot fetch it: it does not know
// the home server's certificate. The app does.)
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import 'api.dart';

/// What the phone does with a clip. Tests put their own functions here:
/// a test has no player, no gallery and no share sheet.
class VideoDevice {
  static bool canPlay = true;
  static Future<String> Function(Uint8List bytes, String name) keep = _keep;
  static Future<void> Function(String file) save = _save;
  static Future<void> Function(String file, String name) share = _share;

  static Future<String> _keep(Uint8List bytes, String name) async {
    final file = File('${Directory.systemTemp.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  static Future<void> _save(String file) async {
    if (!await Gal.hasPermission()) await Gal.requestPermission();
    await Gal.putVideo(file);
  }

  static Future<void> _share(String file, String name) =>
      SharePlus.instance.share(
        ShareParams(
          files: [XFile(file, mimeType: 'video/mp4', name: name)],
          fileNameOverrides: [name],
        ),
      );
}

/// "kevin-20261114-193005.mp4"
String videoName(DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'kevin-${now.year}${two(now.month)}${two(now.day)}-'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}.mp4';
}

/// Fetch the clip at [path] and keep it as a file. Gives the file's place
/// and a name for it.
Future<(String, String)> fetchVideo(Api api, String path) async {
  final name = videoName(DateTime.now());
  return (await VideoDevice.keep(await api.video(path), name), name);
}

/// Save or share a clip straight from the chat, without opening it.
Future<void> videoAction(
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
    final (file, name) = await fetchVideo(api, path);
    if (share) {
      await VideoDevice.share(file, name);
    } else {
      await VideoDevice.save(file);
      say('Saved to your videos');
    }
  } catch (_) {
    say(
      share
          ? 'The video could not be shared.'
          : 'The video could not be saved.',
    );
  }
}

class VideoScreen extends StatefulWidget {
  const VideoScreen({super.key, required this.api, required this.path});
  final Api api;

  /// The clip's address on the server, like "/videos/...".
  final String path;
  @override
  State<VideoScreen> createState() => _VideoState();
}

class _VideoState extends State<VideoScreen> {
  String? file, name, error;
  VideoPlayerController? player;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (f, n) = await fetchVideo(widget.api, widget.path);
      if (!mounted) return;
      setState(() {
        file = f;
        name = n;
      });
    } catch (_) {
      if (mounted) setState(() => error = 'The video could not be loaded.');
      return;
    }
    if (!VideoDevice.canPlay) return;
    try {
      final p = VideoPlayerController.file(File(file!));
      await p.initialize();
      await p.setLooping(true);
      if (!mounted) {
        await p.dispose();
        return;
      }
      p.addListener(() {
        if (mounted) setState(() {});
      });
      setState(() => player = p);
      await p.play();
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'The video could not be played here. '
              'You can still save it or share it.',
        );
      }
    }
  }

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _do(
    Future<void> Function(String file, String name) action,
    String? done,
    String failed,
  ) async {
    final f = file, n = name;
    if (f == null || n == null || busy) return;
    setState(() => busy = true);
    try {
      await action(f, n);
      if (mounted && done != null) _say(done);
    } catch (_) {
      if (mounted) _say(failed);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = file != null && !busy;
    final p = player;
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
                    (f, _) => VideoDevice.save(f),
                    'Saved to your videos',
                    'The video could not be saved.',
                  )
                : null,
          ),
          IconButton(
            tooltip: 'Share',
            icon: const Icon(Icons.share),
            onPressed: ready
                ? () => _do(
                    VideoDevice.share,
                    null,
                    'The video could not be shared.',
                  )
                : null,
          ),
        ],
      ),
      body: Center(
        child: error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
                ),
              )
            : p == null
            ? (file != null && !VideoDevice.canPlay
                  ? const Icon(Icons.movie, color: Colors.white, size: 64)
                  : const CircularProgressIndicator())
            : GestureDetector(
                // A tap stops the clip; one more tap starts it again.
                onTap: () => p.value.isPlaying ? p.pause() : p.play(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: AspectRatio(
                        aspectRatio: p.value.aspectRatio,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            VideoPlayer(p),
                            if (!p.value.isPlaying)
                              const Icon(
                                Icons.play_circle_fill,
                                color: Colors.white70,
                                size: 84,
                              ),
                          ],
                        ),
                      ),
                    ),
                    VideoProgressIndicator(
                      p,
                      allowScrubbing: true,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
