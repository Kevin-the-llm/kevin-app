// "Your day": what is in the brief, and how the home screen and its own page
// show it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/brief.dart';
import 'package:kevin/brief_card.dart';
import 'package:kevin/brief_screen.dart';
import 'package:kevin/day_copy.dart';
import 'package:kevin/demo_api.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:kevin/weather_card_view.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_day_test.dart' show event;
import 'screens_test.dart' show FakeApi, app;
import 'weather_card_test.dart' show hourForm;

/// A Wednesday at noon.
final now = DateTime(2026, 12, 30, 12);

/// A home with Kevin Calendar and Kevin Tasks.
class BriefHome extends FakeApi {
  Map<String, String> servers = {
    'calendar': 'https://calendar.example',
    'tasks': 'https://tasks.example',
  };
  final asked = <String>[];

  /// What the calendar throws instead of an answer.
  Object? calendarProblem;
  bool isOffline = false;
  bool remindersFail = false;

  @override
  Future<dynamic> serverList() async {
    if (isOffline) throw const SocketException('no network');
    return servers;
  }

  @override
  Future<dynamic> calendar(
    String method,
    String path, {
    Object? body,
    String? idempotencyKey,
  }) async {
    asked.add(path);
    if (isOffline) throw const SocketException('no network');
    final problem = calendarProblem;
    if (problem != null) throw problem;
    return {
      'instances': [
        _instance('Dentist', DateTime(2026, 12, 30, 15), location: 'Main St'),
        _instance('Breakfast', DateTime(2026, 12, 30, 8)),
        _instance('Party', DateTime(2026, 12, 31, 20)),
      ],
    };
  }

  Map<String, dynamic> _instance(
    String title,
    DateTime start, {
    String location = '',
  }) => {
    'title': title,
    'location': location,
    'all_day': false,
    'start': start.toIso8601String(),
    'end': start.add(const Duration(hours: 1)).toIso8601String(),
    'status': 'confirmed',
  };

  @override
  Future<dynamic> tasks(String method, String path) async {
    if (isOffline) throw const SocketException('no network');
    return {
      'tasks': [
        {'title': 'Buy bread', 'date': '2026-12-30', 'time': '18:00'},
        {'title': 'Pay the bill', 'deadline': '2026-12-28'},
        {'title': 'Pack', 'date': '2026-12-31'},
        {'title': 'Someday'},
      ],
    };
  }

  @override
  Future<List<Reminder>> reminders() async {
    if (isOffline || remindersFail) throw const SocketException('no network');
    return [
      Reminder('r1', DateTime(2026, 12, 30, 17), 'Call mom'),
      Reminder('r2', DateTime(2026, 12, 30, 9), 'Rang already'),
    ];
  }

  @override
  Future<QuickAnswer?> quickWeather(String text) async {
    if (isOffline || text != weatherAsk) return null;
    return QuickAnswer('Sunny.', 'weather', form: jsonEncode(hourForm()));
  }
}

void main() {
  setUpAll(() => KevinAvatar.live = false);

  group('the brief', () {
    test('has the plans, tasks and reminders of today and tomorrow', () async {
      final home = BriefHome();
      final brief = await getBrief(home, now);

      expect(home.asked, ['/v1/instances?from=2026-12-30&to=2027-01-01']);
      expect(brief.eventsOn(brief.today).map((e) => e.title), [
        'Breakfast',
        'Dentist',
      ]);
      expect(brief.nextEvent!.title, 'Dentist');
      expect(brief.tasksForToday.map((t) => t.title), [
        'Pay the bill',
        'Buy bread',
      ]);
      expect(brief.isLate(brief.tasksForToday.first), isTrue);
      expect(brief.isLate(brief.tasksForToday.last), isFalse);
      expect(brief.remindersLeftToday.map((r) => r.text), ['Call mom']);
      expect(brief.eventsOn(brief.tomorrow).single.title, 'Party');
      expect(brief.tasksForTomorrow.single.title, 'Pack');
      expect(dayInWords(brief), '2 plans, 2 tasks and 1 reminder today.');
    });

    test('plans for the whole day come first', () {
      final brief = Brief(
        madeAt: now,
        events: [
          event('Early', DateTime(2026, 12, 30, 7), DateTime(2026, 12, 30, 8)),
          event(
            'Holiday',
            DateTime(2026, 12, 30),
            DateTime(2026, 12, 31),
            isAllDay: true,
          ),
        ],
      );
      final titles = brief.eventsOn(brief.today).map((e) => e.title);
      expect(titles, ['Holiday', 'Early']);
      expect(brief.nextEvent, isNull);
    });

    test('names a part that did not answer, and keeps the others', () async {
      final home = BriefHome()..calendarProblem = ApiError(502, 'busy');
      final brief = await getBrief(home, now);
      expect(brief.unreachable, [BriefPart.calendar]);
      expect(brief.tasksForToday, hasLength(2));
    });

    test('says nothing about an app this person does not have', () async {
      final notAllowed = BriefHome()..calendarProblem = ApiError(403, 'no');
      expect((await getBrief(notAllowed, now)).unreachable, isEmpty);

      final noCalendar = BriefHome()..servers.remove('calendar');
      expect((await getBrief(noCalendar, now)).unreachable, isEmpty);
      expect(noCalendar.asked, isEmpty);
    });

    test('a lost login is thrown', () {
      final home = BriefHome()..calendarProblem = SignedOut();
      expect(getBrief(home, now), throwsA(isA<SignedOut>()));
    });

    test('does not say "nothing" when a part is missing', () {
      final empty = Brief(madeAt: now);
      expect(dayInWords(empty), 'Nothing planned for today.');
      final partial = Brief(
        madeAt: now,
        tasks: const [DayTask(title: 'Someday')],
        unreachable: const [BriefPart.calendar],
      );
      expect(dayInWords(partial), 'I can only see part of your day.');
    });
  });

  group('the page', () {
    Future<void> openPage(
      WidgetTester t,
      FakeApi api, {
      void Function()? onSignedOut,
    }) async {
      t.view.physicalSize = const Size(400, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        app(
          BriefScreen(
            api: api,
            onSignedOut: onSignedOut ?? () {},
            now: () => now,
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('shows the weather and the day', (t) async {
      await openPage(t, BriefHome());
      expect(find.byType(WeatherCardView), findsOneWidget);
      expect(find.text('3:00 PM to 4:00 PM, Main St'), findsOneWidget);
      expect(find.text('Late, from Mon, Dec 28'), findsOneWidget);
      expect(find.text('6:00 PM'), findsOneWidget);
      expect(find.text('Call mom'), findsOneWidget);
      expect(find.text('Tomorrow'), findsOneWidget);
      expect(find.text('Party'), findsOneWidget);
    });

    testWidgets('says what it cannot reach', (t) async {
      await openPage(t, BriefHome()..isOffline = true);
      expect(
        find.text(
          "I can't reach your calendar, your tasks and your reminders now.",
        ),
        findsOneWidget,
      );
      expect(find.text('Nothing planned for today.'), findsNothing);
    });

    testWidgets('a lost login signs out', (t) async {
      var signOuts = 0;
      final home = BriefHome()..calendarProblem = SignedOut();
      await t.pumpWidget(
        app(
          BriefScreen(api: home, onSignedOut: () => signOuts++, now: () => now),
        ),
      );
      await t.pump();
      await t.pump();
      expect(signOuts, 1);
    });
  });

  group('the home screen', () {
    testWidgets('a tap on the card opens the page', (t) async {
      await t.pumpWidget(app(HomeScreen(api: DemoApi(), onSignedOut: () {})));
      await t.pumpAndSettle();
      await t.tap(find.text('Your day'));
      await t.pumpAndSettle();
      expect(find.byType(BriefScreen), findsOneWidget);
      expect(find.text('Dentist'), findsOneWidget);
    });

    testWidgets('has no card when nothing answers', (t) async {
      final home = BriefHome()..isOffline = true;
      await t.pumpWidget(app(HomeScreen(api: home, onSignedOut: () {})));
      await t.pumpAndSettle();
      expect(find.text('Your day'), findsNothing);
    });

    testWidgets('has no card when the only part of this home is down', (
      t,
    ) async {
      final home = BriefHome()
        ..servers = {}
        ..remindersFail = true;
      await t.pumpWidget(app(HomeScreen(api: home, onSignedOut: () {})));
      await t.pumpAndSettle();
      expect(find.text('Your day'), findsNothing);
    });
  });
}
