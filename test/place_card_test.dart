import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/main.dart';
import 'package:kevin/map_tile.dart';
import 'package:kevin/map_window.dart';
import 'package:kevin/maps_app.dart';
import 'package:kevin/music.dart';
import 'package:kevin/opening_hours.dart';
import 'package:kevin/phone_place.dart';
import 'package:kevin/place_card.dart';
import 'package:kevin/place_card_view.dart';
import 'package:kevin/place_trip.dart';
import 'package:kevin/small_map.dart';
import 'package:material_ui/material_ui.dart';

const workdays = [
  [
    [480, 1050],
  ],
  [
    [480, 1050],
  ],
  [
    [480, 1050],
  ],
  [
    [480, 1050],
  ],
  [
    [480, 1050],
  ],
  <Object>[],
  <Object>[],
];

Map<String, Object?> placeForm() => {
  'device': 'place',
  'name': 'Oak Dental',
  'category': 'Dentist',
  'address': '12 Main St, Ames, IA 50010',
  'phone': '+1 515-555-0100',
  'website': 'https://dental.example/',
  'latitude': 42.03,
  'longitude': -93.63,
  'hours': workdays,
  'at_address': [
    {'name': 'Main Street Bakery', 'category': 'Bakery'},
  ],
  'nearby': <Object>[],
};

String output(Map<String, Object?> form) =>
    '${jsonEncode(form)}\nFound: Oak Dental. The chat shows a card.';

Message answerWith(String tool, String toolOutput) => Message.fromJson({
  'messageId': 'm1',
  'isCreatedByUser': false,
  'content': [
    {
      'type': 'tool_call',
      'tool_call': {'name': tool, 'output': toolOutput},
    },
    {'type': 'text', 'text': 'That is Oak Dental.'},
  ],
});

/// Kevin Maps without a server: one route, and no tiles.
class FakeMapsApi extends Api {
  FakeMapsApi() : super('https://chat.invalid');
  final asked = <(MapPoint, MapPoint)>[];

  @override
  Future<PlaceTrip> placeTrip(MapPoint here, MapPoint place) async {
    asked.add((here, place));
    return PlaceTrip(const Duration(minutes: 18), 19312, [here, place]);
  }

  @override
  Future<Uint8List?> mapTile(TileAddress tile) async => null;
}

/// One field of a tile that holds bytes.
List<int> field(int number, List<int> bytes) => [
  number << 3 | 2,
  bytes.length,
  ...bytes,
];

void main() {
  group('the form', () {
    test('gives the whole card', () {
      final card = placeCard(output(placeForm()))!;
      expect((card.name, card.category), ('Oak Dental', 'Dentist'));
      expect(card.phone, '+15155550100');
      expect(card.website, Uri.parse('https://dental.example/'));
      expect((card.point.latitude, card.point.longitude), (42.03, -93.63));
      expect(card.atAddress.single.name, 'Main Street Bakery');
      expect(card.hours, isNotNull);
    });

    test('without a name or a position gives no card', () {
      for (final bad in [
        '',
        'Not found on the map.',
        '{not json',
        output({...placeForm(), 'device': 'weather'}),
        output({...placeForm(), 'name': ''}),
        output({...placeForm(), 'latitude': '42'}),
        output({...placeForm(), 'latitude': 90}),
      ]) {
        expect(placeCard(bad), isNull, reason: bad);
      }
    });

    test('a value of the wrong kind never breaks the card', () {
      final card = placeCard(
        output({
          ...placeForm(),
          'website': 'javascript:alert(1)',
          'hours': [1, 2],
          'at_address': 'many',
          'nearby': [1, <String, Object>{}],
        }),
      )!;
      expect((card.website, card.hours), (null, null));
      expect(card.atAddress, isEmpty);
      expect(card.nearby, isEmpty);
    });

    test('counts only from the place tool', () {
      final right = answerWith(
        'look_up_place_mcp_errands',
        output(placeForm()),
      );
      expect(right.place!.name, 'Oak Dental');
      expect(right.tools, ['map']);
      final wrong = answerWith('read_page_mcp_web', output(placeForm()));
      expect(wrong.place, isNull);
    });
  });

  testWidgets('the hours say what is true now', (t) async {
    late BuildContext context;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (built) {
            context = built;
            return const SizedBox();
          },
        ),
      ),
    );
    final hours = OpeningHours.from(workdays)!;
    // December 31, 2026 is a Thursday.
    String at(int day, int hour) =>
        hours.describe(context, DateTime(2026, 12, day, hour));
    expect(at(31, 10), 'Open until 5:30 PM');
    expect(at(31, 7), 'Closed. Opens at 8:00 AM');
    expect(at(26, 12), 'Closed. Opens Mon, Dec 28, 8:00 AM');
    final always = OpeningHours.from(
      List.filled(7, [
        [0, 1440],
      ]),
    )!;
    expect(always.describe(context, DateTime(2026, 12, 31)), 'Always open');
    final nights = OpeningHours.from(
      List.filled(7, [
        [960, 1560],
      ]),
    )!;
    final afterMidnight = DateTime(2026, 12, 31, 1);
    expect(nights.describe(context, afterMidnight), 'Open until 2:00 AM');
    expect(OpeningHours.from(List.filled(7, <Object>[])), isNull);
  });

  group('the trip', () {
    test('adds the traffic of now to the best route', () {
      final trip = PlaceTrip.from({
        'routes': [
          {
            'duration': 1000.4,
            'distance': 19312,
            'geometry': '_eywnA~xaxqDo}@?',
          },
          {'duration': 2000, 'distance': 1, 'geometry': ''},
        ],
        'events': [
          [
            {'added_seconds': 80},
          ],
          [
            {'added_seconds': 900},
          ],
        ],
      })!;
      expect(trip.label, '18 min · 12 mi');
      expect(trip.line, hasLength(2));
      expect(trip.line.first.latitude, closeTo(42, 1));
      expect(trip.line.first.longitude, closeTo(-93, 1));
      expect(
        trip.line.last.latitude - trip.line.first.latitude,
        closeTo(0.001, 1e-6),
      );
    });

    test('an answer without a route is no trip', () {
      expect(PlaceTrip.from('error'), isNull);
      expect(PlaceTrip.from({'routes': <Object>[]}), isNull);
    });
  });

  group('the map', () {
    testWidgets('asks only once for a tile that fails', (t) async {
      final asked = <TileAddress>[];
      Future<Uint8List?> fail(TileAddress tile) async {
        asked.add(tile);
        throw Exception('offline');
      }

      // The voice screen builds the card again for every bit of sound.
      for (var build = 0; build < 3; build++) {
        await t.pumpWidget(
          MaterialApp(
            home: SmallMap(
              place: const MapPoint(42.03, -93.63),
              loadTile: fail,
            ),
          ),
        );
        await t.pump();
      }
      expect(asked, isNotEmpty);
      expect(asked.toSet(), hasLength(asked.length));
    });

    test('a tile gives its roads with their names', () {
      // Moves to (2048, 1024), then a line 1024 to the right.
      final road = [
        ...field(2, [0, 0]),
        3 << 3,
        2,
        ...field(4, [9, 0x80, 0x20, 0x80, 0x10, 10, 0x80, 0x10, 0]),
      ];
      final layer = [
        ...field(1, utf8.encode('roads')),
        ...field(2, road),
        ...field(3, utf8.encode('name')),
        ...field(4, field(1, utf8.encode('Elm St'))),
        5 << 3,
        0x80,
        0x20,
      ];
      final bytes = Uint8List.fromList(field(3, layer));
      final shape = readTile(bytes, {'roads'})['roads']!.single;
      expect(shape.kind, ShapeKind.line);
      expect(shape.texts, {'name': 'Elm St'});
      expect(shape.parts.single, const [Offset(0.5, 0.25), Offset(0.75, 0.25)]);
      expect(readTile(bytes, {'water'}), isEmpty);
      final cut = Uint8List.sublistView(bytes, 0, bytes.length - 3);
      expect(() => readTile(cut, {'roads'}), throwsFormatException);
    });

    test('the window holds the whole way', () {
      const size = Size(300, 170);
      const ends = [MapPoint(41.59, -93.62), MapPoint(42.03, -93.63)];
      final window = MapWindow.around(ends, size);
      for (final end in ends) {
        expect((Offset.zero & size).contains(window.place(end)), isTrue);
      }
      expect(window.tiles(), isNotEmpty);
      expect(window.tiles().length, lessThan(7));
    });

    test('one place alone is in the middle, with its streets', () {
      const place = MapPoint(42.03, -93.63);
      final window = MapWindow.around([place], const Size(300, 170));
      expect(window.zoom, 15);
      expect(
        (window.place(place) - const Offset(150, 85)).distance,
        lessThan(1),
      );
    });
  });

  group('the card on the screen', () {
    late FakeMapsApi api;
    late List<bool> asks;
    late bool isAllowed;
    final realFindPhone = findPhone;
    final realRunMusic = runMusic;
    final realCall = callPlace;

    setUp(() {
      api = FakeMapsApi();
      asks = [];
      isAllowed = false;
      findPhone = ({required bool mayAsk}) async {
        asks.add(mayAsk);
        if (mayAsk) isAllowed = true;
        if (!isAllowed) throw const PhonePlaceError(NoPlace.notAsked);
        return const MapPoint(41.59, -93.62);
      };
    });
    tearDown(() {
      findPhone = realFindPhone;
      runMusic = realRunMusic;
      callPlace = realCall;
    });

    Future<void> show(WidgetTester t, Map<String, Object?> form) async {
      await t.pumpWidget(
        MaterialApp(
          theme: KevinApp.theme(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 310,
                child: PlaceCardView(api, placeCard(output(form))!),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('asks for the location only after a tap', (t) async {
      await show(t, placeForm());
      expect(asks, [false]);
      expect(find.textContaining('from here'), findsNothing);
      expect(api.asked, isEmpty);
      await t.tap(find.text('Travel time'));
      await t.pumpAndSettle();
      expect(asks, [false, true]);
      expect(find.text('18 min · 12 mi from here'), findsOneWidget);
      expect(api.asked.single.$2.latitude, 42.03);
    });

    testWidgets('shows the way at once when it may', (t) async {
      isAllowed = true;
      await show(t, placeForm());
      expect(find.text('18 min · 12 mi from here'), findsOneWidget);
    });

    testWidgets('a refusal says what to do, and the rest stays', (t) async {
      findPhone = ({required bool mayAsk}) async =>
          throw const PhonePlaceError(NoPlace.refused);
      await show(t, placeForm());
      expect(find.textContaining('allow location'), findsOneWidget);
      expect(find.text('12 Main St, Ames, IA 50010'), findsOneWidget);
      expect(find.textContaining('Main Street Bakery'), findsOneWidget);
    });

    testWidgets('its buttons open the other apps', (t) async {
      final steps = <MusicStep>[];
      final called = <String>[];
      runMusic = (step) async {
        steps.add(step);
        return null;
      };
      callPlace = (card) async {
        called.add(card.phone);
        return null;
      };
      await show(t, placeForm());
      await t.tap(find.text('Directions'));
      await t.tap(find.text('Call'));
      expect(steps, const [MusicStep('navigate', '42.03,-93.63', 'driving')]);
      expect(called, ['+15155550100']);
    });

    testWidgets('a house has no buttons that it cannot use', (t) async {
      await show(t, {
        ...placeForm(),
        'name': '12 Main St',
        'category': '',
        'phone': '',
        'website': '',
        'hours': null,
      });
      expect(find.text('Call'), findsNothing);
      expect(find.text('Website'), findsNothing);
      expect(find.text('Directions'), findsOneWidget);
    });
  });
}
