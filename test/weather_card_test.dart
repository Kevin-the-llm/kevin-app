import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/main.dart';
import 'package:kevin/weather_card.dart';
import 'package:kevin/weather_card_view.dart';

/// The server's form for a number of days from Thursday, December 24, 2026.
Map<String, Object?> dayForm(int count) => {
  'device': 'weather',
  'place': 'Ankeny, IA',
  'unit': 'F',
  'span': 'days',
  'now': {'temp': 18, 'sky': 'clear', 'text': 'Sunny', 'day': true},
  'days': [
    for (var day = 0; day < count; day++)
      {
        'at': DateTime(2026, 12, 24 + day).toIso8601String().substring(0, 10),
        'sky': const [
          'clear',
          'partly',
          'cloudy',
          'snow',
          'rain',
          'storm',
          'fog',
        ][day % 7],
        'text': 'Sunny',
        'high': 18 + day,
        'low': 13 - day,
        'chance': 15 + day * 5,
        'wind': 19,
        'from': 'W',
      },
  ],
};

/// The server's form for today, hour by hour from noon.
Map<String, Object?> hourForm() => {
  ...dayForm(1),
  'span': 'hours',
  'hours': [
    for (var hour = 12; hour < 24; hour++)
      {
        'at': '2026-12-24T$hour:00',
        'sky': hour == 15 ? 'partly' : 'clear',
        'day': hour < 17,
        'temp': 30 - hour,
        'chance': 0,
        'wind': 10,
        'from': 'NW',
      },
  ],
};

String output(Map<String, Object?> form) =>
    '${jsonEncode(form)}\nIt is 18°F and sunny. The chat shows a card.';

Message answerWith(String tool, String toolOutput) => Message.fromJson({
  'messageId': 'm1',
  'isCreatedByUser': false,
  'content': [
    {
      'type': 'tool_call',
      'tool_call': {'name': tool, 'output': toolOutput},
    },
    {'type': 'text', 'text': 'It is sunny.'},
  ],
});

void main() {
  tearDown(() => weatherInCelsius.value = false);

  Future<void> show(WidgetTester t, Map<String, Object?> form) async {
    await t.pumpWidget(
      MaterialApp(
        theme: KevinApp.theme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 310,
              child: WeatherCardView(weatherCard(output(form))!),
            ),
          ),
        ),
      ),
    );
  }

  group('the form', () {
    test('one day is hour by hour, more are day by day', () {
      final today = weatherCard(output(hourForm()))!;
      expect(today.hourly, isTrue);
      expect(today.hours.first.time, DateTime(2026, 12, 24, 12));
      expect(today.now!.temp, 18);
      final week = weatherCard(output(dayForm(7)))!;
      expect(week.hourly, isFalse);
      expect(week.days, hasLength(7));
      expect(week.days[3].sky, CardSky.snow);
    });

    test('anything that is not a whole form gives no card', () {
      for (final bad in [
        '',
        'It is sunny.',
        '{not json',
        '{"device":"apps","cards":[]}',
        output({...dayForm(1), 'days': <Object>[]}),
        output({...dayForm(1), 'unit': 'K'}),
        output({
          ...dayForm(1),
          'days': [
            {'at': 'soon', 'high': 1, 'low': 0},
          ],
        }),
      ]) {
        expect(weatherCard(bad), isNull, reason: bad);
      }
    });

    test('a value of the wrong kind never breaks the card', () {
      final card = weatherCard(
        output({
          ...dayForm(1),
          'now': 'warm',
          'hours': [1, null],
          'days': [
            {
              'at': '2026-12-24',
              'high': 18,
              'low': 13,
              'sky': 'frogs',
              'chance': 400,
              'wind': 'strong',
              'from': '<b>',
            },
          ],
        }),
      )!;
      final day = card.days.single;
      expect((card.now, card.hourly), (null, false));
      expect((day.sky, day.chance), (CardSky.cloudy, 100));
      expect((day.wind, day.windFrom), (0, ''));
    });
  });

  group('the message', () {
    test('the weather tool gives a card', () {
      final message = answerWith(
        'show_weather_mcp_errands',
        output(dayForm(7)),
      );
      expect(message.weather!.days, hasLength(7));
      expect(message.tools, ['weather']);
    });

    test('another tool cannot fake a card', () {
      final message = answerWith('read_page_mcp_web', output(dayForm(7)));
      expect(message.weather, isNull);
    });
  });

  group('the card', () {
    testWidgets('today shows the hours', (t) async {
      await show(t, hourForm());
      expect(find.text('Thursday • Ankeny, IA'), findsOneWidget);
      expect(find.text('High: 18°   Low: 13°   Precip: 15%'), findsOneWidget);
      expect(find.text('12 PM'), findsOneWidget);
      expect(find.text('Thu'), findsNothing);
    });

    testWidgets('a week shows the days', (t) async {
      await show(t, dayForm(7));
      expect(find.text('Thu'), findsOneWidget);
      expect(find.text('Wed'), findsOneWidget);
      expect(find.text('18° / 13°'), findsOneWidget);
      expect(find.text('12/24'), findsNothing);
    });

    testWidgets('more than a week shows the dates too', (t) async {
      await show(t, dayForm(16));
      expect(find.text('Thu'), findsNWidgets(3));
      expect(find.text('12/24'), findsOneWidget);
      expect(find.text('1/7'), findsOneWidget);
    });

    testWidgets('the wind tab shows the wind', (t) async {
      await show(t, dayForm(2));
      expect(find.text('19 mph'), findsNothing);
      await t.ensureVisible(find.text('Wind'));
      await t.tap(find.text('Wind'));
      await t.pump();
      expect(find.text('19 mph'), findsNWidgets(2));
      expect(find.text('18° / 13°'), findsNothing);
    });

    testWidgets('a tap on °C changes every number', (t) async {
      await show(t, dayForm(1));
      await t.tap(find.text('°C'));
      await t.pump();
      expect(find.text('-8°'), findsOneWidget);
      expect(find.text('-8° / -11°'), findsOneWidget);
    });

    testWidgets('it fits a narrow bubble with large text', (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: KevinApp.theme(Brightness.dark),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: 240,
                  child: WeatherCardView(weatherCard(output(hourForm()))!),
                ),
              ),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull);
    });
  });

  test('an hour is written the way the phone writes the time', () {
    final evening = DateTime(2026, 12, 24, 17);
    expect(hourLabel(evening, use24Hours: false), '5 PM');
    expect(hourLabel(evening, use24Hours: true), '17:00');
    expect(hourLabel(DateTime(2026, 12, 24), use24Hours: false), '12 AM');
  });
}
