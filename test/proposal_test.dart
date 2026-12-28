// In a file without widget tests: those block real connections.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/act_at_once.dart';
import 'package:kevin/api.dart';
import 'package:kevin/music.dart';
import 'package:kevin/proposal_actions.dart';

const id = '3f0c6a52-8a0e-4a86-9a3b-0c9d1d0d6c11';

void main() {
  late HttpServer server;
  late Api api;
  late List<(String, String, dynamic)> calls;
  late Map<String, dynamic> shares;
  var state = 'open';
  var eventStatus = 201;

  dynamic answerTo(HttpRequest request, dynamic body) {
    switch (request.uri.path) {
      case '/api/auth/refresh':
        return {'token': 't'};
      case '/v1/calendars':
        return {
          'calendars': [
            {
              'id': 'c1',
              'name': 'Personal',
              'kind': 'own',
              'role': 'owner',
              'shown': true,
            },
          ],
        };
      case '/v1/settings':
        return {'time_zone': 'America/Chicago', 'event_length_minutes': 60};
      case '/v1/calendars/c1/shares':
        return shares;
      case '/v1/events':
        request.response.statusCode = eventStatus;
        return {'id': id, 'error': 'No.'};
      case '/api/proposals/$id':
        if (body != null) state = body['state'] as String;
        return {
          'id': id,
          'kind': 'event_add',
          'state': state,
          'content': {
            'title': 'Dentist',
            'all_day': false,
            'start': '2027-01-05T15:00',
            'end': null,
            'location': '',
          },
          'result': null,
        };
    }
    return {};
  }

  setUp(() async {
    calls = [];
    state = 'open';
    eventStatus = 201;
    phoneLocked = () async => false;
    shares = {
      'shares': [
        {'role': 'owner'},
      ],
      'everyone': null,
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final text = await utf8.decodeStream(request);
      final body = text.isEmpty ? null : jsonDecode(text);
      calls.add((request.method, request.uri.path, body));
      final answer = answerTo(request, body);
      request.response.write(jsonEncode(answer));
      await request.response.close();
    });
    final address = 'http://127.0.0.1:${server.port}';
    api = Api(
      address,
      refreshCookie: 'refreshToken=x',
      errands: address,
      calendar: address,
    );
  });
  tearDown(() => server.close(force: true));

  List<dynamic> events() => [
    for (final call in calls)
      if (call.$2 == '/v1/events') call.$3,
  ];

  test('an event in my own calendar is added at once', () async {
    await actAtOnce(api, [id]);
    expect(events(), [
      {
        'id': id,
        'calendar_id': 'c1',
        'title': 'Dentist',
        'location': '',
        'all_day': false,
        'start': '2027-01-05T15:00',
        'end': '2027-01-05T16:00',
        'time_zone': 'America/Chicago',
      },
    ]);
    expect(state, 'done');
  });
  test('a shared calendar waits', () async {
    shares = {
      'shares': [
        {'role': 'owner'},
        {'role': 'read'},
      ],
      'everyone': null,
    };
    await actAtOnce(api, [id]);
    expect(events(), isEmpty);
    expect(state, 'open');
  });
  test('a locked phone does nothing', () async {
    phoneLocked = () async => true;
    await actAtOnce(api, [id]);
    expect(events(), isEmpty);
  });
  test('a done one is not done again', () async {
    state = 'done';
    await actAtOnce(api, [id]);
    expect(events(), isEmpty);
  });
  test('a refusal is a failure, not a sign-out', () async {
    eventStatus = 401;
    await actAtOnce(api, [id]);
    expect(state, 'failed');
  });
  test(
    'the end can be on the next day, and a whole day ends the day after',
    () {
      expect(minutesLater('2026-12-31T23:30', 60), '2027-01-01T00:30');
      expect(dayAfter('2026-12-31'), '2027-01-01');
    },
  );
  test('only the errand server can give a proposal', () {
    Message from(String tool) => Message.fromJson({
      'messageId': 'm',
      'content': [
        {
          'type': 'tool_call',
          'tool_call': {
            'name': tool,
            'output': '{"device":"proposal","id":"$id"}\nWords.',
          },
        },
      ],
    });
    expect(from('add_event_mcp_errands').proposals, [id]);
    expect(from('add_event_mcp_web').proposals, isEmpty);
    expect(from('fetch_mcp_web').proposals, isEmpty);
  });
}
