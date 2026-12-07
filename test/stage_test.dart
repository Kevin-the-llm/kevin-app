// The hill on the home screen: which holiday shows when, which act comes
// next, and that a touch stops the show.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/look.dart';
import 'package:kevin/main.dart';
import 'package:kevin/stage.dart';

/// "Random" numbers that are always the lowest one.
class _First implements math.Random {
  @override
  bool nextBool() => false;
  @override
  double nextDouble() => 0;
  @override
  int nextInt(int max) => 0;
}

void main() {
  test('Easter and Thanksgiving are on the right days', () {
    expect(easter(2025), DateTime(2025, 4, 20));
    expect(easter(2026), DateTime(2026, 4, 5));
    expect(easter(2027), DateTime(2027, 3, 28));
    expect(holidayDate(Holiday.thanksgiving, 2026), DateTime(2026, 11, 26));
    expect(holidayDate(Holiday.thanksgiving, 2027), DateTime(2027, 11, 25));
    expect(holidayDate(Holiday.thanksgiving, 2029), DateTime(2029, 11, 22));
  });

  test('a holiday shows from 14 days before until its own day', () {
    expect(holidayOn(DateTime(2026, 11, 11, 23)), isNull);
    expect(holidayOn(DateTime(2026, 11, 12)), Holiday.thanksgiving);
    expect(holidayOn(DateTime(2026, 11, 26, 23, 59)), Holiday.thanksgiving);
    expect(holidayOn(DateTime(2026, 11, 27)), isNull);
    expect(holidayOn(DateTime(2026, 10, 17)), Holiday.halloween);
    expect(holidayOn(DateTime(2026, 3, 22)), Holiday.easter);
    expect(holidayOn(DateTime(2026, 8, 1)), isNull);
  });

  test('when two holidays show, the one that comes first wins', () {
    expect(holidayOn(DateTime(2026, 12, 20)), Holiday.christmas);
    expect(holidayOn(DateTime(2026, 12, 25)), Holiday.christmas);
    expect(holidayOn(DateTime(2026, 12, 26)), Holiday.newYear);
    expect(holidayOn(DateTime(2027, 1, 1)), Holiday.newYear);
    expect(holidayOn(DateTime(2027, 1, 2)), isNull);
  });

  test('each holiday has three acts', () {
    for (final h in Holiday.values) {
      expect(
        Act.values.where((a) => a.holiday == h),
        hasLength(3),
        reason: '$h',
      );
    }
  });

  test('the sky decides which acts can show', () {
    final day = actsFor(null, SkyKind.day),
        night = actsFor(null, SkyKind.night);
    expect(day, contains(Act.bird));
    expect(day, isNot(contains(Act.shootingStar)));
    expect(night, contains(Act.shootingStar));
    expect(night, isNot(contains(Act.bird)));
    expect(day.where((a) => a.holiday != null), isEmpty);
    expect(
      actsFor(Holiday.easter, SkyKind.day),
      containsAll([Act.easterStone, Act.easterRisen, Act.easterEggs]),
    );
  });

  test('the next act is not the same one, and a holiday shows often', () {
    final random = math.Random(7);
    Act? last;
    var special = 0;
    for (var i = 0; i < 400; i++) {
      final act = pickAct(random, Holiday.thanksgiving, SkyKind.day, last);
      expect(act, isNot(last));
      expect(act.holiday, anyOf(isNull, Holiday.thanksgiving));
      if (act.holiday != null) special++;
      last = act;
    }
    expect(special, inInclusiveRange(200, 290));
    for (var i = 0; i < 50; i++) {
      expect(pickAct(random, null, SkyKind.day).holiday, isNull);
    }
  });

  test('the weather decides which acts can show', () {
    final rain = actsFor(null, SkyKind.day, WeatherSky.rain);
    expect(rain, contains(Act.splash));
    expect(rain, isNot(contains(Act.snowman)));
    // His arms hold the umbrella, and no bird flies in the rain.
    expect(rain, isNot(contains(Act.juggle)));
    expect(rain, isNot(contains(Act.bird)));
    expect(actsFor(null, SkyKind.day, WeatherSky.storm), contains(Act.splash));
    final snow = actsFor(null, SkyKind.day, WeatherSky.snow);
    expect(snow, contains(Act.snowman));
    expect(snow, isNot(contains(Act.splash)));
    for (final dry in [null, WeatherSky.clear, WeatherSky.cloudy]) {
      final acts = actsFor(null, SkyKind.day, dry);
      expect(acts, containsAll([Act.juggle, Act.bird]));
      expect(acts, isNot(contains(Act.splash)));
      expect(acts, isNot(contains(Act.snowman)));
    }
  });

  test('bad weather makes the sky grey', () {
    const k = KevinColors.light;
    final noon = DateTime(2026, 11, 15, 12);
    final clear = Sky.at(noon, k, darkTheme: false);
    expect(
      Sky.at(noon, k, darkTheme: false, weather: WeatherSky.clear).top,
      clear.top,
    );
    for (final w in [WeatherSky.cloudy, WeatherSky.rain, WeatherSky.storm]) {
      expect(
        Sky.at(noon, k, darkTheme: false, weather: w).top,
        isNot(clear.top),
        reason: '$w',
      );
    }
  });

  test('the weather can be drawn in every sky', () {
    const size = Size(390, 300);
    const light = KevinColors.light;
    for (final hour in [12, 23]) {
      for (final weather in WeatherSky.values) {
        final sky = Sky.at(
          DateTime(2026, 11, 15, hour),
          light,
          darkTheme: false,
          weather: weather,
        );
        for (final clock in [0.1, 3.0, 6.05]) {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          for (final layer in Layer.values) {
            ScenePainter(
              layer,
              sky,
              clock,
              light.peach,
              weather: weather,
              dry: 195,
              kevinX: 195,
            ).paint(canvas, size);
          }
          recorder.endRecording().dispose();
        }
      }
    }
  });

  test('the server words become a weather', () {
    final w = Weather.from({
      'sky': 'rain',
      'temp': 41.4,
      'unit': 'F',
      'text': 'Light Rain',
    })!;
    expect(w.sky, WeatherSky.rain);
    expect(w.wet, isTrue);
    expect(w.label, '41°F · Light Rain');
    expect(Weather.from({'sky': 'snow'})!.label, '');
    expect(Weather.from({'sky': 'snow'})!.wet, isFalse);
    expect(Weather.from({'sky': 'lava'}), isNull);
    expect(Weather.from({'error': 'no forecast now'}), isNull);
    expect(Weather.from(null), isNull);
  });

  test('in each act Kevin starts and ends in the middle and does not jump', () {
    for (final act in Act.values) {
      expect(showFor(act, 0, 0).dx, 0, reason: '$act start');
      expect(
        showFor(act, 1, act.seconds).dx,
        closeTo(0, 1e-9),
        reason: '$act end',
      );
      var before = showFor(act, 0, 0);
      for (var i = 1; i <= 400; i++) {
        final u = i / 400, now = showFor(act, u, u * act.seconds);
        // He can change sides only while he is off the screen.
        if (!now.gone && !before.gone) {
          expect(
            (now.dx - before.dx).abs(),
            lessThan(0.03),
            reason: '$act at $u',
          );
        }
        if (now.gone) expect(now.dx.abs(), greaterThan(0.8), reason: '$act');
        before = now;
      }
    }
  });

  test('the Easter acts tell the story', () {
    // He runs to the right, away from the stone, and comes back.
    expect(showFor(Act.easterStone, 0.3, 3).move, KevinMove.walk);
    expect(showFor(Act.easterStone, 0.3, 3).turn, greaterThan(0));
    expect(showFor(Act.easterStone, 0.5, 5).gone, isTrue);
    expect(showFor(Act.easterStone, 0.95, 10).gone, isFalse);
    expect(showFor(Act.easterRisen, 0.2, 2).say, isNull);
    expect(showFor(Act.easterRisen, 0.7, 7).say, 'He is risen!');
  });

  test('every act can be drawn at every moment', () {
    const size = Size(390, 300);
    const light = KevinColors.light;
    for (final hour in [6, 12, 18, 23]) {
      final sky = Sky.at(DateTime(2026, 11, 15, hour), light, darkTheme: false);
      for (final act in <Act?>[null, ...Act.values]) {
        for (var i = 0; i <= 20; i++) {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          for (final layer in Layer.values) {
            ScenePainter(
              layer,
              sky,
              3.0,
              light.peach,
              act: act,
              u: i / 20,
              t: i / 20 * (act?.seconds ?? 0),
            ).paint(canvas, size);
          }
          recorder.endRecording().dispose();
        }
      }
    }
  });

  test('no arm hangs down his middle when he looks at you', () {
    // With a turn of 0 (and from the back) each arm is left or right of
    // his middle, and the eight arms are four equal pairs.
    for (final yaw in [0.0, math.pi]) {
      final side = [
        for (var k = 0; k < 8; k++) math.sin(KevinPose.armAngle(k, yaw)),
      ];
      for (final s in side) {
        expect(s.abs(), greaterThan(0.35));
      }
      expect(side.where((s) => s > 0).length, 4);
      for (var k = 0; k < 4; k++) {
        expect(side[k], closeTo(-side[7 - k], 1e-9));
      }
    }
  });

  test('an arm and its mirror arm are on opposite sides', () {
    for (var k = 0; k < 8; k++) {
      expect(KevinPose.mirror(KevinPose.mirror(k)), k);
      expect(
        math.sin(KevinPose.armAngle(KevinPose.mirror(k), 0)),
        closeTo(-math.sin(KevinPose.armAngle(k, 0)), 1e-9),
      );
    }
    // A raised side arm aims straight out from his side, so it reaches as
    // far when he turns left as when he turns right.
    for (final yaw in [-0.9, -0.5, 0.0, 0.4, 0.9]) {
      expect(
        math.sin(KevinPose.raisedAngle(1, yaw)),
        closeTo(math.cos(yaw), 1e-9),
      );
      expect(
        math.sin(KevinPose.raisedAngle(6, yaw)),
        closeTo(-math.cos(yaw), 1e-9),
      );
    }
  });

  testWidgets('a raised arm reaches as far when he turns left as right', (
    t,
  ) async {
    // How far right the paint goes in the rows of the raised arm's end.
    Future<int> rightmost(double turn) async {
      await t.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: KevinAvatar(
              key: ValueKey(turn),
              size: 300,
              still: true,
              shadow: false,
              move: KevinMove.wave,
              turn: turn,
            ),
          ),
        ),
      );
      final paint = t.widget<CustomPaint>(
        find.descendant(
          of: find.byType(KevinAvatar),
          matching: find.byType(CustomPaint),
        ),
      );
      final bytes = await t.runAsync(() async {
        final recorder = ui.PictureRecorder();
        paint.painter!.paint(Canvas(recorder), const Size.square(300));
        final image = await recorder.endRecording().toImage(300, 300);
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        return data!.buffer.asUint8List();
      });
      var most = 0;
      for (var y = 76; y < 110; y++) {
        for (var x = 299; x > most; x--) {
          if (bytes![(y * 300 + x) * 4 + 3] > 0) {
            most = x;
            break;
          }
        }
      }
      return most;
    }

    final left = await rightmost(-0.7), right = await rightmost(0.7);
    expect(left, greaterThan(235)); // past the edge of his head
    expect((left - right).abs(), lessThanOrEqualTo(2));
  });

  testWidgets(
    'the painted still Kevin has no arm under the middle of his body',
    (t) async {
      await t.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: KevinAvatar(size: 300, still: true, shadow: false),
          ),
        ),
      );
      final paint = t.widget<CustomPaint>(
        find.descendant(
          of: find.byType(KevinAvatar),
          matching: find.byType(CustomPaint),
        ),
      );
      final bytes = await t.runAsync(() async {
        final recorder = ui.PictureRecorder();
        paint.painter!.paint(Canvas(recorder), const Size.square(300));
        final image = await recorder.endRecording().toImage(300, 300);
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        return data!.buffer.asUint8List();
      });
      int alpha(int x, int y) => bytes![(y * 300 + x) * 4 + 3];
      expect(alpha(150, 186), 255); // his body is there
      // Under his body, on his middle line: nothing is painted.
      for (var y = 230; y < 262; y += 2) {
        expect(alpha(150, y), 0, reason: 'y = $y');
      }
      // The two front arms are there, one on each side, the same on both.
      for (var y = 232; y < 244; y += 4) {
        expect(alpha(150 - 30, y), 255, reason: 'left, y = $y');
        expect(alpha(150 + 30, y), 255, reason: 'right, y = $y');
      }
    },
  );

  group('the show', () {
    late ValueNotifier<int> touches;

    setUp(() {
      KevinAvatar.live = true;
      KevinStage.now = () => DateTime(2026, 11, 15, 12);
      KevinStage.random = _First();
      touches = ValueNotifier(0);
    });
    tearDown(() {
      KevinAvatar.live = false;
      KevinStage.now = DateTime.now;
      KevinStage.random = math.Random();
    });

    Future<void> open(WidgetTester t, {Weather? weather}) => t.pumpWidget(
      MaterialApp(
        theme: KevinApp.theme(Brightness.light),
        home: Scaffold(
          body: KevinStage(
            hello: 'Hello',
            move: KevinMove.idle,
            touches: touches,
            weather: weather,
          ),
        ),
      ),
    );

    Future<void> wait(WidgetTester t, int seconds) async {
      for (var i = 0; i < seconds * 2; i++) {
        await t.pump(const Duration(milliseconds: 500));
      }
    }

    KevinAvatar kevin(WidgetTester t) => t.widget(find.byType(KevinAvatar));

    testWidgets('starts after 20 seconds with no touch', (t) async {
      await open(t);
      await wait(t, 18);
      expect(kevin(t).move, KevinMove.idle);
      await wait(t, 4);
      // The first Thanksgiving act: he walks away to get a pie.
      expect(kevin(t).move, KevinMove.walk);
    });

    testWidgets('in the rain he has an umbrella, but not over a pie', (
      t,
    ) async {
      await open(t, weather: const Weather(WeatherSky.rain));
      await t.pump(const Duration(milliseconds: 100));
      expect(kevin(t).hold, KevinHold.umbrella);
      await wait(t, 21);
      expect(kevin(t).hold, KevinHold.umbrella); // he walks away for the pie
      await wait(t, 6);
      expect(kevin(t).hold, KevinHold.pie);
    });

    testWidgets('with no rain he has no umbrella', (t) async {
      await open(t, weather: const Weather(WeatherSky.cloudy));
      await t.pump(const Duration(milliseconds: 100));
      expect(kevin(t).hold, KevinHold.none);
    });

    testWidgets('a touch stops it, and the wait starts again', (t) async {
      await open(t);
      await wait(t, 22);
      expect(kevin(t).move, KevinMove.walk);
      touches.value++;
      await t.pump(const Duration(milliseconds: 100));
      expect(kevin(t).move, KevinMove.idle);
      expect(
        t.getTopLeft(find.byType(KevinAvatar)).dx,
        closeTo((800 - 190) / 2, 0.01),
      );
      await wait(t, 18);
      expect(kevin(t).move, KevinMove.idle);
    });

    testWidgets('a touch before the 20 seconds keeps him still', (t) async {
      await open(t);
      for (var i = 0; i < 4; i++) {
        await wait(t, 15);
        touches.value++;
      }
      expect(kevin(t).move, KevinMove.idle);
    });

    testWidgets('time away from the app does not count', (t) async {
      await open(t);
      await wait(t, 10);
      await t.pump(const Duration(minutes: 5));
      await wait(t, 12);
      expect(kevin(t).move, KevinMove.idle);
      await wait(t, 10);
      expect(kevin(t).move, KevinMove.walk);
    });

    testWidgets('an act ends, and another one comes after a short pause', (
      t,
    ) async {
      await open(t);
      await wait(t, 21);
      expect(find.text('Mmm, pie!'), findsNothing);
      await wait(t, 9); // 11 seconds long: he is back with the pie
      expect(find.text('Mmm, pie!'), findsOneWidget);
      await wait(t, 4);
      expect(find.text('Hello'), findsOneWidget);
      expect(kevin(t).hold, KevinHold.none);
      await wait(t, 6);
      // Not the pie again: the leaves fall, and he does not walk away.
      expect(kevin(t).move, KevinMove.idle);
      await wait(t, 3); // about 4 seconds into 9: he hops for a leaf
      expect(kevin(t).move, KevinMove.hop);
    });
  });
}
