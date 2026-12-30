// The calendar, tasks and reminders without a connection: what is saved, which
// questions it answers, and what the answer says.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/day_answer.dart';
import 'package:kevin/day_ask.dart';
import 'package:kevin/day_copy.dart';
import 'package:kevin/store.dart';
import 'package:material_ui/material_ui.dart';

import 'screens_test.dart' show FakeApi, app;
import 'store_upgrade_test.dart' show useSecureBox;

/// A Wednesday.
final now = DateTime(2026, 12, 30, 12);

/// This home's servers, with the answers of the examples in kevin-calendar and
/// kevin-tasks.
class FakeHome extends FakeApi {
  final asked = <String>[];
  bool isThere = true;
  bool mayUseCalendar = true;
  Future<void> Function()? beforeReminders;

  @override
  Future<dynamic> serverList() async => {
    'calendar': 'https://calendar.example',
    'tasks': 'https://tasks.example',
  };

  @override
  Future<dynamic> calendar(
    String method,
    String path, {
    Object? body,
    String? idempotencyKey,
  }) async {
    asked.add(path);
    if (!isThere) throw const SocketExceptionForTest();
    if (!mayUseCalendar) throw ApiError(403, 'not allowed');
    return {
      'instances': [
        {
          'title': 'Team sync',
          'location': 'Room 4',
          'all_day': false,
          'start': '2026-12-31T09:00:00Z',
          'end': '2026-12-31T10:00:00Z',
          'status': 'confirmed',
        },
        {
          'title': 'Called off',
          'location': '',
          'all_day': true,
          'start': '2026-12-31',
          'end': '2027-01-01',
          'status': 'cancelled',
        },
      ],
    };
  }

  @override
  Future<dynamic> tasks(String method, String path) async => {
    'tasks': [
      {'title': 'Buy bread', 'date': '2026-12-31', 'completed_at': null},
      {'title': 'Done', 'completed_at': '2026-12-29T09:30:00Z'},
    ],
  };

  @override
  Future<List<Reminder>> reminders() async {
    await beforeReminders?.call();
    return [Reminder('r1', DateTime(2026, 12, 31, 17), 'Call mom')];
  }
}

class SocketExceptionForTest implements Exception {
  const SocketExceptionForTest();
}

void useModel(String state) {
  const channel = MethodChannel('io.github.kevin_the_llm.kevin/offline_model');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    channel,
    (call) async => call.method == 'status' ? {'state': state} : null,
  );
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

Future<void> signIn() async {
  await Store.setServer('https://chat.example');
  await Store.setCookie('refreshToken=x');
}

DayEvent event(
  String title,
  DateTime start,
  DateTime end, {
  bool isAllDay = false,
  String location = '',
}) => DayEvent(
  title: title,
  location: location,
  isAllDay: isAllDay,
  start: start,
  end: end,
);

DayCopy copyWith({
  List<DayEvent>? events = const [],
  List<DayTask>? tasks = const [],
  List<Reminder> reminders = const [],
}) => DayCopy(savedAt: now, events: events, tasks: tasks, reminders: reminders);

Future<String> answerTo(WidgetTester t, String question, DayCopy? copy) async {
  late String answer;
  await t.pumpWidget(
    app(
      Builder(
        builder: (context) {
          answer = dayAnswer(context, readDayAsk(question, now)!, copy, now);
          return const SizedBox();
        },
      ),
    ),
  );
  return answer;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the copy', () {
    test('is saved while offline Kevin is on', () async {
      useSecureBox();
      useModel('ready');
      await signIn();
      await refreshDayCopy(FakeHome());

      final copy = (await savedDayCopy())!;
      expect(copy.events!.single.title, 'Team sync');
      expect(copy.events!.single.start.toUtc(), DateTime.utc(2026, 12, 31, 9));
      expect(copy.tasks!.single.title, 'Buy bread');
      expect(copy.reminders.single.text, 'Call mom');
    });

    test('is not saved without offline Kevin, or without a login', () async {
      useSecureBox();
      useModel('off');
      await signIn();
      final home = FakeHome();
      await refreshDayCopy(home);
      useModel('ready');
      await Store.setCookie(null);
      await refreshDayCopy(home);
      expect(home.asked, isEmpty);
      expect(await savedDayCopy(), isNull);
    });

    test('is not saved again within minutes', () async {
      useSecureBox();
      useModel('ready');
      await signIn();
      final home = FakeHome();
      await refreshDayCopy(home);
      await refreshDayCopy(home);
      expect(home.asked, hasLength(1));
    });

    test('stays when home is out of reach', () async {
      useSecureBox();
      useModel('ready');
      await signIn();
      final old = DayCopy(
        savedAt: now,
        events: const [],
        tasks: null,
        reminders: const [],
      );
      await Store.setDayCopy(jsonEncode(old));
      await refreshDayCopy(FakeHome()..isThere = false);
      expect((await savedDayCopy())!.savedAt, now);
    });

    test('a sign-out while the servers answer wins', () async {
      useSecureBox();
      useModel('ready');
      await signIn();
      final home = FakeHome()..beforeReminders = () => Store.setCookie(null);
      await refreshDayCopy(home);
      expect(await savedDayCopy(), isNull);
    });

    test('an account without the calendar still gets its tasks', () async {
      useSecureBox();
      useModel('ready');
      await signIn();
      await refreshDayCopy(FakeHome()..mayUseCalendar = false);
      final copy = (await savedDayCopy())!;
      expect(copy.events, isNull);
      expect(copy.tasks, hasLength(1));
    });
  });

  group('the question', () {
    test('names what to show, and from which day', () {
      final today = DateTime(2026, 12, 30);
      final tomorrow = DateTime(2026, 12, 31);
      final asks = {
        "What's on tomorrow?": (DayTopic.everything, tomorrow, 1),
        'what do I have today': (DayTopic.everything, today, 1),
        'Hey Kevin, how does my day look?': (DayTopic.everything, today, 1),
        'how is my week looking': (DayTopic.everything, today, 7),
        'what does tomorrow look like': (DayTopic.everything, tomorrow, 1),
        'am I free on Friday?': (DayTopic.everything, DateTime(2027), 1),
        "What's on my calendar?": (DayTopic.events, null, 1),
        "what's on my calendar tomorrow morning": (
          DayTopic.events,
          tomorrow,
          1,
        ),
        'do I have any meetings on Wednesday': (DayTopic.events, today, 1),
        'show me my schedule for next week': (
          DayTopic.events,
          DateTime(2027, 1, 4),
          7,
        ),
        'any events this weekend': (DayTopic.events, DateTime(2027, 1, 2), 2),
        'what are my tasks?': (DayTopic.tasks, null, 1),
        "what are today's tasks": (DayTopic.tasks, today, 1),
        'show my to-do list': (DayTopic.tasks, null, 1),
        'what tasks do I have tomorrow': (DayTopic.tasks, tomorrow, 1),
        'what are my reminders': (DayTopic.reminders, null, 1),
      };
      for (final MapEntry(key: text, value: expected) in asks.entries) {
        final ask = readDayAsk(text, now);
        expect(
          (ask?.topic, ask?.firstDay, ask?.dayCount),
          expected,
          reason: text,
        );
      }
    });

    test('about anything else goes to the model', () {
      const asks = [
        'what is today',
        "what's tomorrow",
        'what day is it',
        'add a meeting tomorrow',
        'remind me tomorrow',
        'delete my tasks',
        "what's a good schedule for studying",
        "what's on my calendar next month",
        "what's on tv tonight",
        "what's on next Friday",
        'write a meeting agenda',
        'how do I plan my week',
      ];
      for (final ask in asks) {
        expect(readDayAsk(ask, now), isNull, reason: ask);
      }
    });
  });

  group('the answer', () {
    testWidgets('shows the day, with the time it was saved', (t) async {
      final answer = await answerTo(
        t,
        "what's on tomorrow",
        copyWith(
          events: [
            event(
              'Team sync',
              DateTime(2026, 12, 31, 9),
              DateTime(2026, 12, 31, 10),
              location: 'Room 4',
            ),
            event(
              'Holiday',
              DateTime(2026, 12, 31),
              DateTime(2027),
              isAllDay: true,
            ),
            event('Today', DateTime(2026, 12, 30, 9), DateTime(2026, 12, 31)),
          ],
          tasks: const [
            DayTask(title: 'Buy bread', date: '2026-12-31', time: '18:00'),
            DayTask(title: 'Someday'),
          ],
          reminders: [Reminder('r', DateTime(2026, 12, 31, 17), 'Call mom')],
        ),
      );
      expect(
        answer,
        '**Thu, Dec 31**\n\n'
        '- 9:00 AM to 10:00 AM: Team sync (Room 4)\n'
        '- All day: Holiday\n\n'
        '**Tasks**\n\n'
        '- Buy bread (Thu, Dec 31, 6:00 PM)\n\n'
        '**Reminders**\n\n'
        '- Thu, Dec 31, 5:00 PM: Call mom\n\n'
        'Saved on this phone Wed, Dec 30, 12:00 PM. '
        'Later changes are not in it.',
      );
    });

    testWidgets('late tasks count for today, and the list is in order', (
      t,
    ) async {
      final copy = copyWith(
        tasks: const [
          DayTask(title: 'Someday'),
          DayTask(title: 'Today', date: '2026-12-30'),
          DayTask(title: 'Late', deadline: '2026-12-28'),
          DayTask(title: 'Tomorrow', date: '2026-12-31'),
        ],
      );
      expect(
        await answerTo(t, 'what are my tasks today', copy),
        startsWith(
          '**Tasks**\n\n- Late (due Mon, Dec 28)\n- Today (Wed, Dec 30)\n\n',
        ),
      );
      expect(
        await answerTo(t, 'what are my tasks', copy),
        contains('- Tomorrow (Thu, Dec 31)\n- Someday\n'),
      );
    });

    testWidgets('an event over some days is on each of them', (t) async {
      final answer = await answerTo(
        t,
        "what's on my calendar",
        copyWith(
          events: [
            event('Trip', DateTime(2026, 12, 31, 20), DateTime(2027, 1, 2, 8)),
          ],
        ),
      );
      expect(answer, contains('**Thu, Dec 31**\n\n- From 8:00 PM: Trip'));
      expect(answer, contains('**Fri, Jan 1**\n\n- All day: Trip'));
      expect(answer, contains('**Sat, Jan 2**\n\n- Until 8:00 AM: Trip'));
    });

    testWidgets('an empty day, and one after the copy, are told apart', (
      t,
    ) async {
      expect(
        await answerTo(t, 'any events tomorrow', copyWith()),
        startsWith('No events: Thu, Dec 31.'),
      );
      final oldCopy = DayCopy(
        savedAt: DateTime(2026, 12, 10),
        events: const [],
        tasks: const [],
        reminders: const [],
      );
      expect(
        await answerTo(t, 'any events tomorrow', oldCopy),
        startsWith('The saved calendar ends on Thu, Dec 24.'),
      );
      expect(
        await answerTo(t, 'what are my reminders tomorrow', oldCopy),
        startsWith('Reminders are saved only until Thu, Dec 17.'),
      );
    });

    testWidgets('it says when some days have no saved reminders', (t) async {
      final copy = copyWith(
        reminders: [Reminder('r', DateTime(2027, 1, 5, 9), 'Call mom')],
      );
      expect(
        await answerTo(t, 'what are my reminders next week', copy),
        startsWith(
          '**Reminders**\n\n- Tue, Jan 5, 9:00 AM: Call mom\n\n'
          'Reminders are saved only until Wed, Jan 6.',
        ),
      );
      expect(
        await answerTo(t, 'what are my reminders next week', copyWith()),
        startsWith(
          'No reminders.\n\nReminders are saved only until Wed, Jan 6.',
        ),
      );
      expect(
        await answerTo(t, 'what are my reminders tomorrow', copyWith()),
        startsWith('No reminders.\n\nSaved on this phone'),
      );
    });

    testWidgets('without a copy it says so', (t) async {
      expect(
        await answerTo(t, 'any events tomorrow', null),
        contains('not saved on this phone yet'),
      );
    });

    testWidgets('a title cannot bring a link', (t) async {
      final answer = await answerTo(
        t,
        'what are my tasks',
        copyWith(
          tasks: const [DayTask(title: '[Win](https://bad.example)\n# x')],
        ),
      );
      expect(answer, contains(r'- \[Win\]\(https\://bad\.example\) \# x'));
    });
  });
}
