// In a file without widget tests: those block real connections.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';

void main() {
  late HttpServer server;
  late Api api;
  Object answer = const [];

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      final isRenewal = request.uri.path == '/api/auth/refresh';
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(isRenewal ? {'token': 't'} : answer));
      request.response.close();
    });
    final address = 'http://127.0.0.1:${server.port}';
    api = Api(address, refreshCookie: 'refreshToken=x', errands: address);
  });

  tearDown(() => server.close(force: true));

  test('good reminders are read, and broken ones skipped', () async {
    answer = [
      {'id': 'e1', 'at': '2026-12-26T17:00-06:00', 'text': 'Bins'},
      {'id': 'e2'},
    ];
    final reminders = await api.reminders();
    expect(reminders.single.id, 'e1');
    expect(reminders.single.text, 'Bins');
  });

  test('a wrong answer is an error, not "no reminders"', () async {
    answer = {'error': 'x'};
    await expectLater(api.reminders(), throwsA(isA<ApiError>()));
  });
}
