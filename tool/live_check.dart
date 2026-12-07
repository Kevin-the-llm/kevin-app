// Runs the app's own server code against a real server, without a phone.
//
//   SERVER=https://... EMAIL=... PASSWORD=... dart run tool/live_check.dart
//
// It signs in, sends a message, waits for the reply, sends a follow-up that
// only makes sense with the first one, renews the login from the saved
// cookie, lists the chats, with PICTURE=1 asks for a picture and downloads
// it, and with ERRANDS=1 makes an errand in chat and undoes it in the app's
// errand list. Exit code 0 only if every step worked.
import 'dart:io';

import 'package:kevin/api.dart';

Future<List<Message>> ask(
  Api api,
  String text, {
  String? conversationId,
  String? parent,
}) async {
  final id = await api.send(
    text,
    conversationId: conversationId,
    parentMessageId: parent,
  );
  for (var i = 0; i < 300; i++) {
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!await api.replying(id)) break;
  }
  final msgs = await api.messages(id);
  stdout.writeln('  ${msgs.length} messages in $id');
  return msgs;
}

Future<void> main() async {
  final env = Platform.environment;
  String? saved;
  final api = Api(env['SERVER']!, onRefreshCookie: (c) => saved = c);
  final bad = <String>[];
  void check(String what, bool ok) {
    stdout.writeln('${ok ? 'ok  ' : 'FAIL'} $what');
    if (!ok) bad.add(what);
  }

  check('server answers', await api.reachable());
  await api.login(env['EMAIL']!, env['PASSWORD']!);
  check('login gives a refresh cookie', saved != null);

  var msgs = await ask(
    api,
    'Remember this number for this chat: 7391. '
    'Reply with the single word: ok',
  );
  check(
    'first reply arrives',
    msgs.length == 2 && !msgs.last.fromUser && msgs.last.text.isNotEmpty,
  );
  final convo = (await api.conversations()).first.id;
  msgs = await ask(
    api,
    'Which number did I ask you to remember? Number only.',
    conversationId: convo,
    parent: msgs.last.id,
  );
  check(
    'follow-up stays in the same chat and keeps context',
    msgs.length == 4 && msgs.last.text.contains('7391'),
  );

  if (env['PICTURE'] == '1') {
    msgs = await ask(api, 'Make a picture of a red apple on a white table.');
    final pics = msgs.last.pictures;
    check('picture reply lists pictures', pics.isNotEmpty);
    if (pics.isNotEmpty) {
      // The same call the full-screen view, Save and Share use.
      final bytes = await api.picture(pics.first);
      final jpeg = bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;
      final png = bytes.length > 2 && bytes[0] == 0x89 && bytes[1] == 0x50;
      check(
        'picture downloads as a real image (${bytes.length} bytes)',
        bytes.length > 10000 && (jpeg || png),
      );
    }
  }

  if (env['ERRANDS'] == '1') {
    // The errand server: same login, second address.
    final before = (await api.errands()).length;
    msgs = await ask(
      api,
      'Tell me when this page changes: '
      'https://example.com/live-check',
    );
    final mine = await api.errands();
    check('an errand made in chat shows in the app', mine.length == before + 1);
    check(
      'the errand is said in plain words',
      mine.isNotEmpty && mine.last.text.contains('example.com/live-check'),
    );
    final acts = await api.activity();
    check('activity lists it', acts.any((a) => a.what == 'created'));
    await api.approvals();
    if (mine.isNotEmpty) await api.undoErrand(mine.last.id);
    check('undo removes it', (await api.errands()).length == before);
  }

  // A second Api object with only the saved cookie: what the app has after a
  // restart.
  final again = Api(env['SERVER']!, refreshCookie: saved);
  final chats = await again.conversations();
  check('saved cookie renews the login', chats.any((c) => c.id == convo));

  await again.logout();
  stdout.writeln(bad.isEmpty ? 'ALL OK' : 'FAILED: ${bad.join('; ')}');
  exit(bad.isEmpty ? 0 : 1);
}
