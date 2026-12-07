// Asks a real server for a video, with the app's own server code.
//
//   SERVER=https://... EMAIL=... PASSWORD=... EXPECT=made|refused \
//     dart run tool/video_check.dart
//
// EXPECT=made     the account is an admin: a clip must come back, and its
//                 bytes must be fetched through the server's front door.
// EXPECT=refused  a normal account: no clip, and a reply that says so.
// Exit code 0 only if every step worked.
import 'dart:io';

import 'package:kevin/api.dart';

Future<void> main() async {
  final env = Platform.environment;
  final api = Api(env['SERVER']!);
  final made = env['EXPECT'] != 'refused';
  final bad = <String>[];
  void check(String what, bool ok) {
    stdout.writeln('${ok ? 'ok  ' : 'FAIL'} $what');
    if (!ok) bad.add(what);
  }

  await api.login(env['EMAIL']!, env['PASSWORD']!);
  final started = DateTime.now();
  final id = await api.send(
    'Make a 3 second video of a red kite that flies '
    'in a blue sky. Use the video tool now.',
  );
  for (var i = 0; i < 300; i++) {
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!await api.replying(id)) break;
  }
  final reply = (await api.messages(id)).last;
  stdout.writeln(
    '  after ${DateTime.now().difference(started).inSeconds} s, '
    'tools ${reply.tools}: ${reply.text}',
  );
  if (made) {
    check('the reply has one clip', reply.videos.length == 1);
    check('the reply has the first frame', reply.pictures.isNotEmpty);
    check('the bare link is not in the text', !reply.text.contains('/videos/'));
    if (reply.videos.isNotEmpty) {
      final bytes = await api.video(reply.videos.first);
      stdout.writeln('  clip: ${bytes.length} bytes');
      // An MP4 file has "ftyp" at byte 4.
      check(
        'the clip is an MP4 file',
        bytes.length > 100000 &&
            String.fromCharCodes(bytes.sublist(4, 8)) == 'ftyp',
      );
      File(env['OUT'] ?? '/tmp/kevin-video-check.mp4').writeAsBytesSync(bytes);
    }
  } else {
    check('the reply has no clip', reply.videos.isEmpty);
    check('the reply is not empty', reply.text.isNotEmpty);
  }
  exit(bad.isEmpty ? 0 : 1);
}
