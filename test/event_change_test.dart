// Moving and deleting an event: which one, what changes, and its card.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/act_at_once.dart';
import 'package:kevin/api.dart';
import 'package:kevin/event_changes.dart';
import 'package:kevin/music.dart';
import 'package:kevin/proposal_card.dart';
import 'package:material_ui/material_ui.dart';

import 'proposal_card_test.dart'
    show ProposalApi, app, buttons, id, settle, tag;

/// An event as Kevin Calendar gives it in full.
Map<String, dynamic> event(
  String eventId,
  String title, {
  String start = '2027-01-05T15:00',
  String end = '2027-01-05T16:00',
  bool allDay = false,
  String? rrule,
  String zone = 'America/Chicago',
  bool hidden = false,
}) => {
  'id': eventId,
  'title': title,
  'calendar_id': 'c1',
  'all_day': allDay,
  'start': start,
  'end': end,
  'time_zone': allDay ? null : zone,
  'rrule': rrule,
  'series_id': null,
  'details_hidden': hidden,
  'revision': 3,
};

/// A calendar with some events. Its search also finds other words, as the real
/// one does with a description.
class EventsApi extends ProposalApi {
  EventsApi(this.events) {
    content = {'title': 'dentist', 'day': null};
  }
  final List<Map<String, dynamic>> events;

  /// Every change that was sent: method, path and body.
  final changes = <(String, String, Object?)>[];
  final searches = <Map<String, String>>[];
  Object? changeFails;

  @override
  Future<dynamic> calendar(
    String method,
    String path, {
    Object? body,
    String? idempotencyKey,
  }) async {
    final address = Uri.parse(path);
    if (address.path == '/v1/search') {
      searches.add(address.queryParameters);
      return {
        'upcoming': [for (final event in events) _found(event)],
        'earlier': const [],
      };
    }
    if (!address.path.startsWith('/v1/events/')) {
      return super.calendar(method, path, body: body);
    }
    if (method == 'GET') {
      return events.firstWhere((event) => path.endsWith(event['id'] as String));
    }
    final failure = changeFails;
    if (failure != null) throw failure;
    expect(idempotencyKey, id);
    changes.add((method, path, body));
    return {'revision': 4};
  }

  Map<String, dynamic> _found(Map<String, dynamic> event) => {
    ...event,
    'event_id': event['id'],
    if (event['all_day'] == false) 'start': '${event['start']}:00Z',
    if (event['all_day'] == false) 'end': '${event['end']}:00Z',
  };
}

EventsApi moveApi(
  List<Map<String, dynamic>> events, {
  String? newDay,
  String? newTime,
}) => EventsApi(events)
  ..kind = 'event_move'
  ..content = {
    'title': 'dentist',
    'day': null,
    'new_day': newDay,
    'new_time': newTime,
  };

EventsApi deleteApi(List<Map<String, dynamic>> events) =>
    EventsApi(events)..kind = 'event_delete';

void main() {
  setUp(() {
    final realPhoneLocked = phoneLocked;
    phoneLocked = () async => false;
    addTearDown(() => phoneLocked = realPhoneLocked);
  });

  group('which event', () {
    test('only one with every word in its own title', () {
      expect(hasEveryWord('Dentist, Dr. Lee', 'dentist lee'), isTrue);
      expect(hasEveryWord('Dentist visit', 'dent'), isTrue);
      expect(hasEveryWord('Call Sam', 'dentist'), isFalse);
      expect(hasEveryWord('Café with Ana', 'café'), isTrue);
    });

    test('a word in the description alone is not enough', () async {
      final api = deleteApi([event('e1', 'Call Sam')]);
      await actAtOnce(api, [id]);
      expect(api.changes, isEmpty);
      expect(api.state, 'failed');
      expect(api.result['why'], "I can't find that event.");
    });

    test('the day it is on now limits the search', () async {
      final api = deleteApi([event('e1', 'Dentist')]);
      api.content = {'title': 'dentist', 'day': '2026-12-31'};
      await lookUpEvent(api, api.now);
      expect(api.searches.single, {
        'q': 'dentist',
        'from': '2026-12-31',
        'to': '2027-01-01',
      });
    });

    test('two that fit wait for a choice', () async {
      final api = deleteApi([
        event('e1', 'Dentist'),
        event('e2', 'Dentist Sam'),
      ]);
      await actAtOnce(api, [id]);
      expect(api.changes, isEmpty);
      expect(api.state, 'open');
    });

    final notForKevin = [
      ('a repeating one', event('e1', 'Dentist', rrule: 'FREQ=WEEKLY')),
      ('a hidden one', event('e1', 'Dentist', hidden: true)),
      ('one in another zone', event('e1', 'Dentist', zone: 'Asia/Tokyo')),
      (
        'a time for a whole day',
        event(
          'e1',
          'Dentist',
          start: '2027-01-05',
          end: '2027-01-06',
          allDay: true,
        ),
      ),
    ];
    for (final (name, wrongEvent) in notForKevin) {
      test('$name is left to Kevin Calendar', () async {
        final api = moveApi([wrongEvent], newTime: '09:00');
        await actAtOnce(api, [id]);
        expect(api.changes, isEmpty);
        expect(api.result['why'], 'Change this one in Kevin Calendar.');
      });
    }
  });

  group('the new time', () {
    Map<String, dynamic> move(
      String start,
      String end,
      String? day,
      String? time,
    ) => movedTimes(
      {'all_day': !start.contains('T'), 'start': start, 'end': end},
      {'new_day': day, 'new_time': time},
    );

    test('keeps what was not said, and the length', () {
      expect(move('2027-01-05T15:00', '2027-01-05T16:30', '2027-01-07', null), {
        'all_day': false,
        'start': '2027-01-07T15:00',
        'end': '2027-01-07T16:30',
      });
      expect(move('2027-01-05T15:00', '2027-01-05T16:30', null, '23:00'), {
        'all_day': false,
        'start': '2027-01-05T23:00',
        'end': '2027-01-06T00:30',
      });
      expect(move('2027-01-04', '2027-01-09', '2027-01-11', null), {
        'all_day': true,
        'start': '2027-01-11',
        'end': '2027-01-16',
      });
    });

    test('that is the old one changes nothing', () {
      expect(
        () =>
            move('2027-01-05T15:00', '2027-01-05T16:00', '2027-01-05', '15:00'),
        throwsA(isA<CannotChange>()),
      );
    });
  });

  test('a move in my own calendar is done at once', () async {
    final api = moveApi([event('e1', 'Dentist')], newDay: '2027-01-07');
    await actAtOnce(api, [id]);
    final (method, path, body) = api.changes.single;
    expect('$method $path', 'PATCH /v1/events/e1');
    expect(body, {
      'base_revision': 3,
      'start': '2027-01-07T15:00',
      'end': '2027-01-07T16:00',
    });
    expect(api.state, 'done');
  });

  test('a shared calendar and a locked phone wait', () async {
    final api = deleteApi([event('e1', 'Dentist')])..isShared = true;
    await actAtOnce(api, [id]);
    api.isShared = false;
    phoneLocked = () async => true;
    await actAtOnce(api, [id]);
    expect(api.changes, isEmpty);
    expect(api.state, 'open');
  });

  group('the card', () {
    Future<void> show(WidgetTester t, EventsApi api) async {
      t.view.physicalSize = const Size(380, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(Scaffold(body: ProposalCard(api, id))));
      await settle(t);
    }

    testWidgets('shows a move as old and new time, and Undo moves it back', (
      t,
    ) async {
      final api = moveApi([event('e1', 'Dentist')], newTime: '09:30')
        ..isShared = true;
      await show(t, api);
      expect(tag(t), 'Move this event?');
      expect(find.text('From: Tue, Jan 5, 3:00 PM to 4:00 PM'), findsOneWidget);
      expect(find.text('To: Tue, Jan 5, 9:30 AM to 10:30 AM'), findsOneWidget);
      expect(find.text('Personal. Others see this calendar.'), findsOneWidget);
      await t.tap(find.text('Move it'));
      await settle(t);
      expect(tag(t), 'Moved');

      await t.tap(find.text('Undo'));
      await settle(t);
      expect(api.changes.last.$3, {
        'base_revision': 4,
        'start': '2027-01-05T15:00',
        'end': '2027-01-05T16:00',
      });
      expect(tag(t), 'Taken back');
    });

    testWidgets('Undo of a move that someone changed since says so', (t) async {
      final api = moveApi([event('e1', 'Dentist')], newTime: '09:30');
      await show(t, api);
      await t.tap(find.text('Move it'));
      await settle(t);
      api.changeFails = ApiError(409, 'Changed.');
      await t.tap(find.text('Undo'));
      await settle(t);
      expect(find.text('This event was changed. Look at it first.'), findsOne);
      expect(tag(t), 'Moved');
    });

    testWidgets('deletes the one that was picked, and Undo restores it', (
      t,
    ) async {
      final api = deleteApi([
        event('e1', 'Dentist'),
        event('e2', 'Dentist Sam'),
      ]);
      await show(t, api);
      expect(find.text('Which one?'), findsOneWidget);
      await t.tap(find.textContaining('Dentist Sam'));
      await settle(t);
      expect(api.changes, isEmpty);
      await t.tap(find.text('Delete it'));
      await settle(t);
      expect(tag(t), 'Deleted');
      await t.tap(find.text('Undo'));
      await settle(t);
      expect(
        [for (final change in api.changes) '${change.$1} ${change.$2}'],
        ['DELETE /v1/events/e2', 'POST /v1/events/e2/restore'],
      );
    });

    testWidgets('an event that was changed meanwhile is shown again', (
      t,
    ) async {
      final api = moveApi([event('e1', 'Dentist')], newTime: '09:30');
      await show(t, api);
      api.changeFails = ApiError(409, 'Changed.');
      await t.tap(find.text('Move it'));
      await settle(t);
      expect(tag(t), 'Not moved');
      expect(find.textContaining('This event was changed.'), findsOneWidget);
      expect(buttons(t), ['Move it', 'No']);
    });

    testWidgets('after a broken line, another try sends the same again', (
      t,
    ) async {
      final api = moveApi([event('e1', 'Dentist')], newTime: '09:30');
      await show(t, api);
      api.changeFails = const SocketException('Broken off.');
      await t.tap(find.text('Move it'));
      await settle(t);
      expect(buttons(t), ['Try again', 'No']);
      // It did arrive, so the event is already there. It must not move twice.
      api.changeFails = null;
      api.events.single['start'] = '2027-01-05T09:30';
      await t.tap(find.text('Try again'));
      await settle(t);
      expect(api.changes.single.$3, {
        'base_revision': 3,
        'start': '2027-01-05T09:30',
        'end': '2027-01-05T10:30',
      });
      expect(tag(t), 'Moved');
    });

    testWidgets('with no such event it can only look again', (t) async {
      await show(t, deleteApi([]));
      expect(find.text("I can't find that event."), findsOneWidget);
      expect(buttons(t), ['Look again', 'No']);
    });

    testWidgets('a whole day shows its last day', (t) async {
      await show(
        t,
        deleteApi([
          event(
            'e1',
            'Dentist',
            start: '2027-01-04',
            end: '2027-01-09',
            allDay: true,
          ),
        ]),
      );
      expect(find.text('Mon, Jan 4 to Fri, Jan 8, all day'), findsOneWidget);
    });
  });
}
