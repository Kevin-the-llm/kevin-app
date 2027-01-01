import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/music.dart';

/// Which model entry the app picks for an ask, against a small test server.
void thinkingTests() {
  group('thinking', () {
    late HttpServer server;
    late List<String> specs;
    late List<Object?> sorted;
    late String chosen;
    late String effortAnswer;
    late int effortStatus;

    String entry(String name, {bool tools = false}) => jsonEncode({
      'name': name,
      'preset': {'endpoint': 'e', 'model': 'm'},
      if (tools) 'mcpServers': ['errands'],
    });

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      specs = [
        entry('assistant', tools: true),
        entry('assistant-quick', tools: true),
        entry('locked-phone'),
        entry('locked-phone-quick'),
      ];
      sorted = [];
      chosen = '';
      effortAnswer = '{"think": false}';
      effortStatus = 200;
      server.listen((r) async {
        r.response.headers.contentType = ContentType.json;
        final text = await utf8.decoder.bind(r).join();
        if (r.uri.path == '/api/auth/refresh') {
          r.response.write('{"token": "t1"}');
        } else if (r.uri.path == '/api/config') {
          r.response.write('{"modelSpecs": {"list": [${specs.join(', ')}]}}');
        } else if (r.uri.path == '/api/effort') {
          sorted.add((jsonDecode(text) as Map)['text']);
          r.response.statusCode = effortStatus;
          r.response.write(effortAnswer);
        } else {
          chosen = '${(jsonDecode(text) as Map)['spec']}';
          r.response.write('{"conversationId": "c1"}');
        }
        await r.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    Api api() => Api(
      'http://localhost:${server.port}',
      refreshCookie: 'refreshToken=x',
      errands: 'http://localhost:${server.port}',
    );

    test('an easy ask goes to the entry that does not think', () async {
      await api().send('good morning', spoken: true);
      expect(chosen, 'assistant-quick');
      // Only the person's own words are sorted, not the hint for speech.
      expect(sorted, ['good morning']);
    });

    test('a hard ask goes to the entry that thinks', () async {
      effortAnswer = '{"think": true}';
      await api().send('plan my week');
      expect(chosen, 'assistant');
    });

    test('Kevin thinks when the check fails', () async {
      effortStatus = 500;
      await api().send('good morning');
      expect(chosen, 'assistant');
      effortStatus = 200;
      effortAnswer = '[]';
      await api().send('good morning');
      expect(chosen, 'assistant');
    });

    test('an older server without quick entries is not asked', () async {
      specs = [entry('assistant', tools: true), entry('locked-phone')];
      await api().send('good morning');
      expect(chosen, 'assistant');
      expect(sorted, isEmpty);
    });

    test('an ask with a photo always thinks', () async {
      await api().send(
        'what is this',
        files: [
          {'file_id': 'f1'},
        ],
      );
      expect(chosen, 'assistant');
      expect(sorted, isEmpty);
    });

    test('a locked phone uses its own quick entry, never one with '
        'tools', () async {
      await api().send('good morning', locked: true);
      expect(chosen, 'locked-phone-quick');
      specs[3] = entry('locked-phone-quick', tools: true);
      await api().send('good morning', locked: true);
      expect(chosen, 'locked-phone');
    });
  });
}

void main() {
  errandAddressTests();
  thinkingTests();
  test('a locked-phone entry that lists tools is not used', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final sentPaths = <String>[];
    server.listen((r) async {
      r.response.headers.contentType = ContentType.json;
      if (r.uri.path == '/api/auth/refresh') {
        r.response.write('{"token": "t1"}');
      } else if (r.uri.path == '/api/config') {
        r.response.write(
          '{"modelSpecs": {"list": ['
          '{"name": "assistant", "preset": {"endpoint": "e"}}, '
          '{"name": "locked-phone", "preset": {"endpoint": "e"}, '
          '"mcpServers": ["errands"]}]}}',
        );
      } else {
        sentPaths.add(r.uri.path);
        r.response.write('{}');
      }
      await r.response.close();
    });
    final api = Api(
      'http://127.0.0.1:${server.port}',
      refreshCookie: 'refreshToken=x',
    );
    await expectLater(
      api.send('hello', locked: true),
      throwsA(isA<NoLockedChat>()),
    );
    expect(sentPaths, isEmpty);
  });
  test('a picture path stays on the chat server', () {
    expect(isPicturePath('/images/u/1.jpg'), isTrue);
    for (final bad in [
      '@evil.example/x.jpg',
      '.evil.example/x.jpg',
      '//evil.example/x.jpg',
      r'/\evil.example/x.jpg',
      'https://evil.example/x.jpg',
      '/images/a b.jpg',
      '',
      null,
      7,
    ]) {
      expect(isPicturePath(bad), isFalse, reason: '$bad');
    }
    final m = Message.fromJson({
      'messageId': 'p1',
      'isCreatedByUser': false,
      'attachments': [
        {'filepath': '@evil.example/x.jpg', 'width': 10, 'height': 10},
        {'filepath': '/images/u/ok.jpg', 'width': 10, 'height': 10},
      ],
    });
    expect(m.pictures, ['/images/u/ok.jpg']);
  });
  test('a reply LibreChat saved as an error part is failed', () {
    // What LibreChat keeps when the model answers with an error (seen in QA
    // of #48): error false, one content part of type error, no text.
    final m = Message.fromJson({
      'messageId': 'e1',
      'isCreatedByUser': false,
      'error': false,
      'content': [
        {
          'type': 'error',
          'error': 'An error occurred while processing the request',
        },
      ],
    });
    expect(m.failed, isTrue);
    expect(m.text, isEmpty);
  });
  test('a normal reply is not failed', () {
    final m = Message.fromJson({
      'messageId': 'ok',
      'isCreatedByUser': false,
      'content': [
        {'type': 'text', 'text': 'Hello.'},
      ],
    });
    expect(m.failed, isFalse);
  });
  test('the server address is cleaned up', () {
    expect(
      cleanServerAddress('https://http://kevin.example.com'),
      'https://kevin.example.com',
    );
    expect(cleanServerAddress('https:/kevin.home'), 'https://kevin.home');
    expect(cleanServerAddress('http://kevin.home'), isNull);
    expect(
      withoutDirectionMarks('Pay here \u202Etxet\u202C ok \u2066x\u2069'),
      'Pay here txet ok x',
    );
    expect(withoutDirectionMarks('שלום hello'), 'שלום hello');
    expect(Conversation('c', 'Pay \u202Ewon', null).title, 'Pay won');
    expect(cleanServerAddress('HTTP://kevin.home'), isNull);
    expect(
      cleanServerAddress('https://https://kevin.home/'),
      'https://kevin.home',
    );
    expect(cleanServerAddress('  kevin.home  '), 'https://kevin.home');
    expect(
      cleanServerAddress('https://kevin.example.com/c/new'),
      'https://kevin.example.com',
    );
    expect(
      cleanServerAddress('HTTPS://kevin.home:8443'),
      'https://kevin.home:8443',
    );
    expect(cleanServerAddress('httpbin.home'), 'https://httpbin.home');
    expect(cleanServerAddress('https://[::1]:3080'), 'https://[::1]:3080');
    expect(cleanServerAddress('[fd00::5]'), 'https://[fd00::5]');
    expect(
      cleanServerAddress('https://192.0.2.10:8443/'),
      'https://192.0.2.10:8443',
    );
  });
  test('an address with no host is refused', () {
    for (final typed in [
      '',
      'https://',
      '  https://  ',
      'http://',
      'https://http://',
      'ftp://kevin.home',
      'kevin home',
      'https://kevin home',
      'https://https:',
    ]) {
      expect(cleanServerAddress(typed), isNull, reason: typed);
    }
  });
  test('a reply with a tool call and pictures', () {
    final m = Message.fromJson({
      'messageId': 'abc',
      'isCreatedByUser': false,
      'content': [
        {'type': 'think', 'think': 'hidden'},
        {
          'type': 'tool_call',
          'tool_call': {'name': 'image_mcp_images', 'output': 'ok'},
        },
        {'type': 'text', 'text': 'I made 2 options.'},
      ],
      'attachments': [
        {'filepath': '/images/u/1.jpg', 'width': 768, 'height': 768},
        {'filepath': '/images/u/2.jpg', 'width': 768, 'height': 768},
        {'filepath': '/files/notes.txt'},
      ],
    });
    expect(m.fromUser, isFalse);
    expect(m.text, 'I made 2 options.');
    expect(m.tools, ['images']);
    expect(m.pictures, ['/images/u/1.jpg', '/images/u/2.jpg']);
  });

  test(
    'a reply with a clip: the address comes from the tool, not the text',
    () {
      const good = '/videos/0123456789abcdef0123456789abcdef/kevin_00007_.mp4';
      final m = Message.fromJson({
        'messageId': 'v',
        'isCreatedByUser': false,
        'content': [
          {
            'type': 'tool_call',
            'tool_call': {
              'name': 'video_mcp_images',
              'output': 'The video is ready.\n\nhttps://chat.example$good',
            },
          },
          {
            'type': 'text',
            // The model changed one letter of the link when it copied it.
            'text':
                'Here is your puppy video!\n\n'
                'https://chat.example/videos/0123456789abcdef0123456789abcdeX/kevin_00007_.mp4',
          },
        ],
        'attachments': [
          {'filepath': '/images/u/frame.jpg', 'width': 1280, 'height': 704},
        ],
      });
      expect(m.videos, [good]);
      expect(m.pictures, ['/images/u/frame.jpg']);
      expect(m.text, 'Here is your puppy video!');
    },
  );

  test(
    'a clip link in the text alone is found too, and a user cannot make one',
    () {
      const good = '/videos/0123456789abcdef0123456789abcdef/kevin_00007_.mp4';
      final kevin = Message.fromJson({
        'messageId': 'v2',
        'isCreatedByUser': false,
        'content': [
          {
            'type': 'text',
            'text': 'Done: [your video](https://chat.example$good)',
          },
        ],
      });
      expect(kevin.videos, [good]);
      expect(kevin.text, 'Done:');
      final user = Message.fromJson({
        'messageId': 'u2',
        'isCreatedByUser': true,
        'text': 'see $good',
      });
      expect(user.videos, isEmpty);
      expect(user.text, 'see $good');
    },
  );

  test('text can be a string or an object with a value', () {
    final m = Message.fromJson({
      'messageId': 'x',
      'isCreatedByUser': false,
      'content': [
        {
          'type': 'text',
          'text': {'value': 'one'},
        },
        {'type': 'text', 'text': 'two'},
      ],
    });
    expect(m.text, 'one\n\ntwo');
  });

  test('a user message with plain text and no parts', () {
    final m = Message.fromJson({
      'messageId': 'u',
      'isCreatedByUser': true,
      'text': 'hello',
    });
    expect(m.fromUser, isTrue);
    expect(m.text, 'hello');
    expect(m.pictures, isEmpty);
  });

  test(
    'a question that finds a broken connection is asked once more',
    () async {
      // A small server that cuts the first "are you done?" question, as a
      // phone does with a saved connection when the app was in the background.
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var asked = 0;
      server.listen((r) async {
        if (r.uri.path == '/api/auth/refresh') {
          r.response.headers.contentType = ContentType.json;
          r.response.write('{"token": "t"}');
        } else {
          asked++;
          if (asked == 1) {
            (await r.response.detachSocket(writeHeaders: false)).destroy();
            return;
          }
          r.response.headers.contentType = ContentType.json;
          r.response.write('{"active": false}');
        }
        await r.response.close();
      });
      final api = Api(
        'http://127.0.0.1:${server.port}',
        refreshCookie: 'refreshToken=x',
      );
      expect(await api.replying('c1'), isFalse);
      expect(asked, 2);
    },
  );

  test('an old login that hides the models is renewed, then asked again', () async {
    // The settings page answers everybody. With an old login it does not
    // refuse: it only leaves the models out.
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var logins = 0, settings = 0;
    String? sentWith;
    server.listen((r) async {
      r.response.headers.contentType = ContentType.json;
      final login = r.headers.value(HttpHeaders.authorizationHeader);
      if (r.uri.path == '/api/auth/refresh') {
        logins++;
        r.response.write('{"token": "t$logins"}');
      } else if (r.uri.path == '/api/config') {
        settings++;
        r.response.write(
          login == 'Bearer t2'
              ? '{"modelSpecs": {"list": [{"name": "assistant", "preset": {"endpoint": "e"}}]}}'
              : '{}',
        );
      } else {
        sentWith = login;
        r.response.statusCode = 500;
        r.response.write('{"message": "stop here"}');
      }
      await r.response.close();
    });
    final api = Api(
      'http://127.0.0.1:${server.port}',
      refreshCookie: 'refreshToken=x',
    );
    // The message goes out: the stop comes from the send, not from "no model".
    await expectLater(
      api.send('hello'),
      throwsA(
        isA<ApiError>().having(
          (e) => '$e',
          'words',
          isNot(contains('no model')),
        ),
      ),
    );
    expect(logins, 2);
    expect(settings, 2);
    expect(sentWith, 'Bearer t2');
  });

  test('calls at the same time share one login renewal', () async {
    // Like the real server: a renewal replaces the key, and the old key
    // then fails. Five calls at once must not sign the person out.
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var key = 1, renewals = 0;
    server.listen((r) async {
      r.response.headers.contentType = ContentType.json;
      if (r.uri.path == '/api/auth/refresh') {
        renewals++;
        if (r.headers.value(HttpHeaders.cookieHeader) != 'refreshToken=k$key') {
          r.response.statusCode = 401;
          r.response.write(
            '"Refresh token expired or not found for this user"',
          );
        } else {
          key++;
          r.response.cookies.add(Cookie('refreshToken', 'k$key'));
          r.response.write('{"token": "t$key"}');
        }
      } else {
        r.response.write('{"conversations": []}');
      }
      await r.response.close();
    });
    final saved = <String?>[];
    final api = Api(
      'http://127.0.0.1:${server.port}',
      refreshCookie: 'refreshToken=k1',
      onRefreshCookie: saved.add,
    );
    await Future.wait([for (var i = 0; i < 5; i++) api.conversations()]);
    expect(renewals, 1);
    expect(api.refreshCookie, 'refreshToken=k2');
    expect(saved, ['refreshToken=k2']);
  });

  test('a busy server does not sign the person out', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var busy = true;
    server.listen((r) async {
      r.response.headers.contentType = ContentType.json;
      if (r.uri.path == '/api/auth/refresh' && busy) {
        r.response.statusCode = 503;
      } else if (r.uri.path == '/api/auth/refresh') {
        r.response.write('{"token": "t"}');
      } else {
        r.response.write('{"conversations": []}');
      }
      await r.response.close();
    });
    final api = Api(
      'http://127.0.0.1:${server.port}',
      refreshCookie: 'refreshToken=k1',
    );
    await expectLater(api.conversations(), throwsA(isA<ApiError>()));
    expect(api.refreshCookie, 'refreshToken=k1');
    busy = false;
    expect(await api.conversations(), isEmpty);
  });

  test('a renewal key the server refuses ends the login', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) async {
      r.response.statusCode = 401;
      await r.response.close();
    });
    final api = Api(
      'http://127.0.0.1:${server.port}',
      refreshCookie: 'refreshToken=old',
    );
    await expectLater(api.conversations(), throwsA(isA<SignedOut>()));
    expect(api.refreshCookie, isNull);
  });

  test('a saved quick answer from the house counts as a home answer', () {
    final lights = Message.fromJson({
      'messageId': 'q1',
      'sender': quickHomeSender,
      'text': 'Done. I turned on the office lights.',
    });
    expect(lights.tools, ['home']);
    // A person cannot make one: only an answer counts.
    final asked = Message.fromJson({
      'messageId': 'q0',
      'isCreatedByUser': true,
      'sender': quickHomeSender,
      'text': 'hi',
    });
    expect(asked.tools, isEmpty);
  });

  group('a 401 from the errand server', () {
    late HttpServer server;
    var renewal = 200;
    var renewals = 0;
    var roleAsked = 0;
    int? refuseFromRenewal;
    var role = '{"voices": false, "parent": false}';
    var roleStatus = 200;

    setUp(() async {
      renewal = 200;
      renewals = 0;
      roleAsked = 0;
      refuseFromRenewal = null;
      role = '{"voices": false, "parent": false}';
      roleStatus = 200;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        r.response.headers.contentType = ContentType.json;
        await utf8.decoder.bind(r).join();
        if (r.uri.path == '/api/auth/refresh') {
          renewals++;
          var status = renewal;
          if (refuseFromRenewal != null && renewals >= refuseFromRenewal!) {
            status = 401;
          }
          r.response.statusCode = status;
          r.response.write(status == 200 ? '{"token": "t1"}' : '{}');
        } else if (r.uri.path == '/api/voice/role') {
          roleAsked++;
          r.response.statusCode = roleStatus;
          r.response.write(roleStatus == 200 ? role : '{}');
        } else {
          r.response.statusCode = 401;
          r.response.write('{"error": "sign in again"}');
        }
        await r.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    Api api() => Api(
      'http://localhost:${server.port}',
      refreshCookie: 'refreshToken=x',
      errands: 'http://localhost:${server.port}',
    );

    test(
      'for an account that is not an owner is "not for this account"',
      () async {
        await expectLater(
          api().quietHours(),
          throwsA(isA<NotForThisAccount>()),
        );
      },
    );

    test('for a parent is "cannot check now", not "not for you"', () async {
      role = '{"voices": false, "parent": true}';
      final error = await api().quietHours().then<Object?>(
        (_) => null,
        onError: (Object e) => e,
      );
      expect(error, isA<ApiError>());
      expect(error, isNot(isA<NotForThisAccount>()));
      expect(error, isNot(isA<SignedOut>()));
      expect((error as ApiError).status, 503);
    });

    test('a login that ends during the role check is a sign-out', () async {
      // Renewals: 1 before the first call, 2 after its 401, 3 after the role
      // door's 401. Only the third is refused.
      roleStatus = 401;
      refuseFromRenewal = 3;
      await expectLater(api().quietHours(), throwsA(isA<SignedOut>()));
      expect(roleAsked, greaterThan(0));
    });

    test('when the renewal itself is refused is a sign-out', () async {
      renewal = 401;
      await expectLater(api().quietHours(), throwsA(isA<SignedOut>()));
    });
  });

  group('the quick door', () {
    late HttpServer server;
    late List<(String, Object?)> calls;
    var answer = '{"handled": false}';
    var status = 200;
    var hasLockedDoor = true;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      calls = [];
      hasLockedDoor = true;
      answer = '{"handled": false}';
      status = 200;
      server.listen((r) async {
        r.response.headers.contentType = ContentType.json;
        final body = await utf8.decoder.bind(r).join();
        if (r.uri.path == '/api/auth/refresh') {
          r.response.write('{"token": "t1"}');
        } else if (r.uri.path == '/api/config') {
          r.response.write(
            '{"modelSpecs": {"list": [{"name": "assistant", '
            '"preset": {"endpoint": "ollama", "model": "m", '
            '"modelLabel": "Kevin"}}]}}',
          );
        } else {
          calls.add((r.uri.path, body.isEmpty ? null : jsonDecode(body)));
          final isQuick = r.uri.path.startsWith('/api/quick');
          r.response.statusCode = isQuick ? status : 201;
          if (r.uri.path == '/api/quick/locked' && !hasLockedDoor) {
            r.response.statusCode = 404;
          }
          r.response.write(isQuick ? answer : '{}');
        }
        await r.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    // The errand server is the same test server.
    Api api() => Api(
      'http://localhost:${server.port}',
      refreshCookie: 'refreshToken=x',
      errands: 'http://localhost:${server.port}',
    );

    test('a handled ask gives the answer and its kind', () async {
      answer =
          '{"handled": true, "text": " Turned on the TV ", "kind": "home"}';
      final got = await api().quick('office lights on');
      expect((got?.text, got?.kind), ('Turned on the TV', 'home'));
      expect(got?.tools, ['home']);
      // An older server said "lights"; that is the house too.
      expect(const QuickAnswer('Done.', 'lights').tools, ['home']);
      expect(const QuickAnswer('Sunny.', 'weather').tools, isEmpty);
      expect(calls.single.$1, '/api/quick');
      expect(calls.single.$2, {
        'text': 'office lights on',
        'clock': true,
        'phone': true,
      });
    });

    test('a quick timer carries the clock app\'s step', () async {
      answer = jsonEncode({
        'handled': true,
        'text': 'The clock app on this phone now has a timer of 5 minutes.',
        'kind': 'clock',
        'form': '{"device": "clock", "do": "timer", "seconds": 300}',
      });
      final got = await api().quick('set a timer for 5 minutes');
      expect(got?.tools, ['clock']);
      expect(got?.steps, [const MusicStep('timer', '', '300')]);
    });

    test(
      'a locked phone asks the locked door, and never the open one',
      () async {
        answer =
            '{"handled": true, "text": "Turned on the TV", "kind": "home"}';
        final got = await api().quickLocked('turn on the tv');
        expect((got?.text, got?.kind), ('Turned on the TV', 'home'));
        expect(calls.single.$1, '/api/quick/locked');
        expect(calls.single.$2, {
          'text': 'turn on the tv',
          'clock': true,
          'phone': true,
        });
        answer = '{"handled": false}';
        expect(await api().quickLocked('unlock the door'), isNull);
        expect(calls.last.$1, '/api/quick/locked');
      },
    );

    test('an older server gives a locked phone the weather', () async {
      hasLockedDoor = false;
      answer = '{"handled": true, "text": "Sunny.", "kind": "weather"}';
      expect((await api().quickLocked('weather'))?.text, 'Sunny.');
      expect(calls.last.$1, '/api/quick/weather');
    });

    test(
      'a clock answer without a step it can run goes to the model',
      () async {
        answer = jsonEncode({
          'handled': true,
          'text': 'Done.',
          'kind': 'clock',
          'form': '{"device": "clock", "do": "timer", "seconds": 0}',
        });
        expect(await api().quick('set a timer'), isNull);
      },
    );

    test(
      'not handled, an error, or a login refusal is null, never a throw',
      () async {
        expect(await api().quick('a poem'), isNull);
        for (final s in [401, 404, 500]) {
          status = s;
          answer = '{"error": "no"}';
          expect(await api().quick('weather'), isNull, reason: '$s');
        }
      },
    );

    test('a slow door is given up, and the model gets the ask', () async {
      final old = Api.quickPatience;
      Api.quickPatience = const Duration(milliseconds: 50);
      addTearDown(() => Api.quickPatience = old);
      await server.close(force: true);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        if (r.uri.path == '/api/auth/refresh') {
          r.response.write('{"token": "t1"}');
          await r.response.close();
        }
        // Any other call is never answered.
      });
      expect(await api().quick('weather'), isNull);
    });

    test(
      'a save puts the ask, then the answer under it, into the chat',
      () async {
        final id = await api().saveQuick(
          'c1',
          parentMessageId: 'm2',
          ask: 'office lights on',
          answer: const QuickAnswer('Done.', 'home'),
        );
        expect(calls.map((c) => c.$1), [
          '/api/messages/c1',
          '/api/messages/c1',
        ]);
        final ask = calls[0].$2 as Map, said = calls[1].$2 as Map;
        expect(
          (ask['parentMessageId'], ask['text'], ask['isCreatedByUser']),
          ('m2', 'office lights on', true),
        );
        expect(
          (said['parentMessageId'], said['text'], said['isCreatedByUser']),
          (ask['messageId'], 'Done.', false),
        );
        expect(said['sender'], quickHomeSender);
        expect(id, said['messageId']);
      },
    );

    test('a saved weather answer still has its card when read back', () async {
      const form =
          '{"device":"weather","place":"Ankeny, IA","unit":"F","span":"days",'
          '"days":[{"at":"2026-12-24","sky":"clear","high":18,"low":13}]}';
      await api().saveQuick(
        'c1',
        parentMessageId: 'm2',
        ask: 'weather',
        answer: const QuickAnswer('It is 18°F.', 'weather', form: form),
      );
      final saved = Map<String, dynamic>.from(calls[1].$2 as Map);
      final read = Message.fromJson(saved);
      expect(read.text, 'It is 18°F.');
      expect(read.tools, ['weather']);
      expect(read.weather!.place, 'Ankeny, IA');
    });

    test('a failed save gives null', () async {
      await server.close(force: true);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        r.response.headers.contentType = ContentType.json;
        if (r.uri.path == '/api/auth/refresh') {
          r.response.write('{"token": "t1"}');
        } else if (r.uri.path == '/api/config') {
          r.response.write(
            '{"modelSpecs": {"list": [{"name": "a", '
            '"preset": {"endpoint": "ollama"}}]}}',
          );
        } else {
          r.response.statusCode = 404;
          r.response.write('{"error": "Conversation not found"}');
        }
        await r.response.close();
      });
      expect(
        await api().saveQuick(
          'gone',
          parentMessageId: null,
          ask: 'weather',
          answer: const QuickAnswer('Sunny.', 'weather'),
        ),
        isNull,
      );
    });
  });

  test('the server address loses its trailing slash', () {
    expect(Api('https://chat.example/').base, 'https://chat.example');
  });
}

/// A chat server whose list of other servers is [serverList]. It counts
/// every other call in [otherCalls].
Future<Api> apiWithServerList(
  String serverList,
  List<String> otherCalls,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen((r) async {
    r.response.headers.contentType = ContentType.json;
    if (r.uri.path == '/api/auth/refresh') {
      r.response.write('{"token": "t"}');
    } else if (r.uri.path == serverListPath) {
      r.response.write(serverList);
    } else {
      otherCalls.add(r.uri.path);
      r.response.write('[]');
    }
    await r.response.close();
  });
  return Api(
    'http://127.0.0.1:${server.port}',
    refreshCookie: 'refreshToken=x',
  );
}

// (errand server address)
void errandAddressTests() {
  test(
    'with no errand server listed, no errand call is sent anywhere',
    () async {
      final otherCalls = <String>[];
      final api = await apiWithServerList('{"version": 1}', otherCalls);
      await expectLater(api.errands(), throwsA(isA<ApiError>()));
      expect(otherCalls, isEmpty);
    },
  );

  test('a listed errand server that is not https is not used', () async {
    final otherCalls = <String>[];
    final api = await apiWithServerList(
      '{"version": 1, "errands": "http://errands.example.com"}',
      otherCalls,
    );
    await expectLater(api.errands(), throwsA(isA<ApiError>()));
    expect(otherCalls, isEmpty);
  });

  test('the errand server comes from the chat server\'s list', () {
    const serverList = {'version': 1, 'errands': 'https://todo.example.com'};
    expect(listedAddress(serverList, 'errands'), 'https://todo.example.com');
  });

  test(
    'an address that is not clean https is not used, and none is guessed',
    () {
      expect(
        listedAddress({'errands': 'http://todo.example.com'}, 'errands'),
        isNull,
      );
      expect(listedAddress({'errands': 7}, 'errands'), isNull);
      expect(listedAddress({'version': 1}, 'errands'), isNull);
      expect(listedAddress('a web page', 'errands'), isNull);
      expect(listedAddress(null, 'errands'), isNull);
    },
  );
}
