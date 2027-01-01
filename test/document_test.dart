import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/document.dart';
import 'package:kevin/shared.dart';

Map<String, Object> phoneFile(String name, {String type = ''}) => {
  'name': name,
  'type': type,
  'bytes': Uint8List.fromList([1]),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the name decides the kind of a file, then what Android says', () {
    expect(
      readableType('Lease.PDF', 'application/octet-stream'),
      'application/pdf',
    );
    expect(readableType('1234', 'application/pdf'), 'application/pdf');
    expect(readableType('main.dart', 'text/x-dart'), 'text/plain');
    expect(readableType('song.mp3', 'audio/mpeg'), isNull);
    expect(readableType('old.doc', 'application/msword'), isNull);
  });

  test('pictures among the files are photos, and bad files are named', () {
    final picked = filesFrom([
      phoneFile('a.pdf'),
      {
        'name': 'cat.jpg',
        'photo': {
          'bytes': Uint8List.fromList([2]),
          'width': 3,
          'height': 4,
        },
      },
      {'name': 'film.pdf', 'error': 'too_big'},
      {'name': 'gone.pdf', 'error': 'unreadable'},
      {'name': 'empty.txt', 'type': 'text/plain', 'bytes': Uint8List(0)},
      phoneFile('film.mp4', type: 'video/mp4'),
    ]);
    expect(picked.documents.single.name, 'a.pdf');
    expect(picked.photos.single.width, 3);
    expect(picked.problems, [
      'film.pdf is too big for Kevin.',
      'gone.pdf could not be opened.',
      'empty.txt is empty.',
      'Kevin can\'t read this kind of file: film.mp4',
    ]);
    expect(filesFrom(null).documents, isEmpty);
  });

  test('only a link alone gets a question', () {
    expect(
      askAboutLinkAlone('https://a.example/x'),
      'What does this page say? https://a.example/x',
    );
    expect(askAboutLinkAlone('Is https://a.example/x true?'), startsWith('Is'));
    expect(askAboutLinkAlone('hello'), 'hello');
  });

  test('the Share menu gives what waits, and each new one', () async {
    const channel = MethodChannel('io.github.kevin_the_llm.kevin/shared');
    final phone =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Object? waiting = {
      'text': ' https://a.example/x ',
      'files': [phoneFile('a.pdf')],
    };
    phone.setMockMethodCallHandler(channel, (call) async {
      final taken = waiting;
      waiting = null;
      return taken;
    });
    final shared = <SharedContent>[];
    await ShareMenu.listen(shared.add);
    expect(shared.single.text, 'https://a.example/x');
    expect(shared.single.files.documents.single.name, 'a.pdf');

    Future<void> newShare() => phone.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('shared')),
      null,
    );
    await newShare();
    expect(shared, hasLength(1), reason: 'nothing waits');
    waiting = {'text': 'second', 'files': <Object>[]};
    await newShare();
    expect(shared.last.text, 'second');
    ShareMenu.stop();
    phone.setMockMethodCallHandler(channel, null);
  });

  test('a message from the server names the files the person sent', () {
    final message = Message.fromJson({
      'messageId': 'u1',
      'isCreatedByUser': true,
      'text': 'Read it',
      'files': [
        {'filepath': '/images/u/1.png', 'type': 'image/png', 'filename': 'a'},
        {
          'filepath': '/uploads/u/1',
          'type': 'application/pdf',
          'filename': 'lease.pdf',
        },
      ],
    });
    expect(message.documents, ['lease.pdf']);
  });

  group('with a chat server', () {
    late HttpServer server;
    late Api api;
    late List<(String, String)> requests;
    Object? uploadAnswer;
    var uploadStatus = 200;

    setUp(() async {
      HttpOverrides.global = null;
      requests = [];
      uploadStatus = 200;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final body = utf8.decode(
          await request.expand((piece) => piece).toList(),
          allowMalformed: true,
        );
        final path = request.uri.path;
        requests.add((path, body));
        Object? answer = {};
        if (path == '/api/auth/refresh') answer = {'token': 't', 'user': {}};
        if (path == '/api/config' || path == '/api/models') answer = {};
        if (path == '/api/files') {
          request.response.statusCode = uploadStatus;
          answer = uploadAnswer;
        }
        if (path.startsWith('/api/agents/chat/')) {
          answer = {'conversationId': 'c1'};
        }
        if (path == '/api/messages/c1') {
          answer = [
            {
              'messageId': 'u1',
              'isCreatedByUser': true,
              'text': 'x',
              'files': [
                {'type': 'application/pdf', 'filename': 'a.pdf'},
                {'type': 'application/pdf', 'filename': 'b.pdf'},
              ],
            },
          ];
        }
        if (path == '/api/config') {
          answer = {
            'modelSpecs': {
              'list': [
                {
                  'name': 'assistant',
                  'default': true,
                  'preset': {'endpoint': 'ollama', 'maxContextTokens': 60000},
                },
              ],
            },
          };
        }
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(answer));
        await request.response.close();
      });
      api = Api(
        'http://127.0.0.1:${server.port}',
        refreshCookie: 'refreshToken=x',
      );
    });
    tearDown(() => server.close(force: true));

    final lease = Document(
      'my "lease"\r\n.pdf',
      'application/pdf',
      Uint8List.fromList([1]),
    );

    test('a file goes up with a safe name, for its words', () async {
      uploadAnswer = {
        'file_id': 'f1',
        'filepath': '/uploads/u/f1',
        'type': 'application/pdf',
        'filename': 'lease.pdf',
        'text': 'twelve words',
      };
      final sent = await api.sendDocument(lease);
      expect(sent.file['file_id'], 'f1');
      expect(sent.file.containsKey('text'), isFalse);
      expect(sent.textLength, 12);
      final body = requests.last.$2;
      expect(body, contains('name="tool_resource"\r\n\r\ncontext'));
      expect(body, contains('filename="my%20%22lease%22%0D%0A.pdf"'));
    });

    test('a scan, a broken file and a whole library', () async {
      uploadStatus = 500;
      uploadAnswer = {'message': 'No text found in document'};
      await expectLater(
        api.sendDocument(lease),
        throwsA(isA<NoWordsInDocument>()),
      );
      uploadAnswer = {'message': 'Error processing file'};
      await expectLater(api.sendDocument(lease), throwsA(isA<ApiError>()));
      uploadStatus = 200;
      uploadAnswer = {'filepath': '/uploads/u/f1', 'text': 'a' * 1000001};
      await expectLater(
        api.sendDocument(lease),
        throwsA(isA<ApiError>().having((e) => e.status, 'status', 413)),
      );
    });

    test('all files of a chat share the room of the model', () async {
      await api.send(
        'hi',
        files: [
          {'file_id': 'f1', 'type': 'application/pdf'},
          {'file_id': 'p1', 'type': 'image/png'},
        ],
      );
      expect(jsonDecode(requests.last.$2)['fileTokenLimit'], 20000);
      await api.messages('c1');
      await api.send('and then?', conversationId: 'c1');
      expect(jsonDecode(requests.last.$2)['fileTokenLimit'], 10000);
    });
  });
}
