// Kevin's hill on the home screen, and what happens there when nobody
// touches the app.
//
//   the sky     follows the clock: a morning, a day, an evening and a night
//   an act      a short show. The first one starts after 20 seconds with no
//               touch. A touch stops it.
//   the weather the sky shows the weather at home: clouds, rain, snow, a
//               storm, fog or wind. In the rain Kevin has an umbrella.
//   a holiday   has three acts of its own. They show from 14 days before
//               the holiday until the end of the holiday.
//
// Everything is drawn in code: no picture file, no sound.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import 'api.dart' show Weather, WeatherSky;
import 'kevin_avatar.dart';
import 'look.dart';

enum Holiday {
  newYear,
  valentine,
  stPatrick,
  easter,
  july4,
  halloween,
  thanksgiving,
  christmas,
}

/// Easter Sunday of [year] (the rule for the calendar that we use).
DateTime easter(int year) {
  final a = year % 19, b = year ~/ 100, c = year % 100;
  final d = b ~/ 4, e = b % 4, f = (b + 8) ~/ 25, g = (b - f + 1) ~/ 3;
  final h = (19 * a + b - d - g + 15) % 30;
  final i = c ~/ 4, k = c % 4;
  final l = (32 + 2 * e + 2 * i - h - k) % 7;
  final m = (a + 11 * h + 22 * l) ~/ 451;
  final month = (h + l - 7 * m + 114) ~/ 31;
  final day = (h + l - 7 * m + 114) % 31 + 1;
  return DateTime(year, month, day);
}

DateTime holidayDate(Holiday h, int year) => switch (h) {
  Holiday.newYear => DateTime(year, 1, 1),
  Holiday.valentine => DateTime(year, 2, 14),
  Holiday.stPatrick => DateTime(year, 3, 17),
  Holiday.easter => easter(year),
  Holiday.july4 => DateTime(year, 7, 4),
  Holiday.halloween => DateTime(year, 10, 31),
  // The fourth Thursday of November.
  Holiday.thanksgiving => DateTime(
    year,
    11,
    22 + (DateTime.thursday - DateTime(year, 11, 22).weekday) % 7,
  ),
  Holiday.christmas => DateTime(year, 12, 25),
};

/// The holiday that shows on this day, or null. A holiday shows from 14 days
/// before it until its own day. If two show, the one that comes first wins.
Holiday? holidayOn(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  Holiday? best;
  var bestDays = 15;
  for (final h in Holiday.values) {
    for (final year in [now.year, now.year + 1]) {
      final date = holidayDate(h, year);
      // Hours, then rounded: a day with a clock change is not 24 hours long.
      final days = (date.difference(today).inHours / 24).round();
      if (days >= 0 && days <= 14 && days < bestDays) {
        best = h;
        bestDays = days;
      }
    }
  }
  return best;
}

enum SkyKind { morning, day, evening, night }

class Sky {
  const Sky(this.kind, this.top, this.bottom, this.hour);
  final SkyKind kind;
  final Color top, bottom;

  /// The time as a number: 13.5 is half past one.
  final double hour;

  bool get dark => kind == SkyKind.night;

  static Sky at(
    DateTime now,
    KevinColors k, {
    required bool darkTheme,
    WeatherSky? weather,
  }) {
    final hour = now.hour + now.minute / 60;
    final kind = hour < 5 || hour >= 20
        ? SkyKind.night
        : hour < 8
        ? SkyKind.morning
        : hour < 17
        ? SkyKind.day
        : SkyKind.evening;
    var (top, bottom) = switch (kind) {
      SkyKind.morning => (const Color(0xFFFDEBD8), const Color(0xFFFFE3A8)),
      SkyKind.day => (k.bg, k.bg),
      SkyKind.evening => (const Color(0xFFF6C9D4), const Color(0xFFFFEFC4)),
      SkyKind.night => (const Color(0xFF2E3360), const Color(0xFF6B5B8C)),
    };
    // Bad weather makes the sky grey.
    final (grey, much) = switch (weather) {
      WeatherSky.cloudy ||
      WeatherSky.fog ||
      WeatherSky.snow => (const Color(0xFFDDE1E7), 0.6),
      WeatherSky.rain => (const Color(0xFFB9C1CC), 0.75),
      WeatherSky.storm => (const Color(0xFF8E96A6), 0.85),
      _ => (Colors.transparent, 0.0),
    };
    if (much > 0) {
      final to = kind == SkyKind.night
          ? Color.lerp(grey, const Color(0xFF1E2238), 0.75)!
          : grey;
      top = Color.lerp(top, to, much)!;
      bottom = Color.lerp(bottom, to, much * 0.85)!;
    }
    if (darkTheme) {
      // A dark screen stays dark: the sky keeps only a little of its colour.
      final keep = kind == SkyKind.night ? 0.45 : 0.16;
      top = Color.lerp(k.bg, top, keep)!;
      bottom = Color.lerp(k.bg, bottom, keep)!;
    }
    return Sky(kind, top, bottom, hour);
  }
}

/// One short show.
enum Act {
  stroll(9),
  nap(11),
  juggle(8, dry: true),
  peek(10),
  spin(8),
  bird(8, day: true, dry: true),
  butterfly(9, day: true, dry: true),
  shootingStar(6, night: true, dry: true),
  splash(10, weather: WeatherSky.rain),
  snowman(12, weather: WeatherSky.snow),
  newYearFireworks(9, holiday: Holiday.newYear),
  newYearConfetti(8, holiday: Holiday.newYear),
  newYearCount(9, holiday: Holiday.newYear),
  valentineHearts(8, holiday: Holiday.valentine),
  valentineHug(7, holiday: Holiday.valentine),
  valentineKiss(6, holiday: Holiday.valentine),
  cloverFind(10, holiday: Holiday.stPatrick),
  rainbow(9, holiday: Holiday.stPatrick),
  goldCoins(8, holiday: Holiday.stPatrick),
  easterStone(11, holiday: Holiday.easter),
  easterRisen(10, holiday: Holiday.easter),
  easterEggs(12, holiday: Holiday.easter),
  julyFireworks(9, holiday: Holiday.july4),
  sparkler(8, holiday: Holiday.july4),
  march(9, holiday: Holiday.july4),
  ghost(9, holiday: Holiday.halloween),
  pumpkin(8, holiday: Holiday.halloween),
  bat(8, holiday: Holiday.halloween),
  pie(11, holiday: Holiday.thanksgiving),
  leaves(9, holiday: Holiday.thanksgiving),
  turkey(12, holiday: Holiday.thanksgiving),
  snow(10, holiday: Holiday.christmas),
  tree(11, holiday: Holiday.christmas),
  present(9, holiday: Holiday.christmas);

  const Act(
    this.seconds, {
    this.holiday,
    this.day = false,
    this.night = false,
    this.dry = false,
    this.weather,
  });
  final double seconds;
  final Holiday? holiday;

  /// Only when the sun is up / only at night.
  final bool day, night;

  /// Not when rain or snow comes down.
  final bool dry;

  /// Only in this weather. A storm counts as rain.
  final WeatherSky? weather;
}

/// True when [a] is an act for this day: a normal act or an act of [holiday].
bool _inSeason(Act a, Holiday? holiday) {
  if (a.holiday == null) return true;
  return a.holiday == holiday;
}

/// The acts that can show now.
List<Act> actsFor(Holiday? holiday, SkyKind sky, [WeatherSky? weather]) {
  final now = weather == WeatherSky.storm ? WeatherSky.rain : weather;
  final falls = now == WeatherSky.rain || now == WeatherSky.snow;
  return [
    for (final a in Act.values)
      if (_inSeason(a, holiday) &&
          (a.weather == null || a.weather == now) &&
          !(a.dry && falls) &&
          !(a.day && sky == SkyKind.night) &&
          !(a.night && sky != SkyKind.night))
        a,
  ];
}

/// The next act. In a holiday, more than half of the acts are holiday acts.
/// The same act does not show two times in a row.
Act pickAct(
  math.Random random,
  Holiday? holiday,
  SkyKind sky, [
  Act? last,
  WeatherSky? weather,
]) {
  var pool = actsFor(holiday, sky, weather).where((a) => a != last).toList();
  if (holiday != null) {
    final special = random.nextDouble() < 0.6;
    final part = pool.where((a) => (a.holiday != null) == special).toList();
    if (part.isNotEmpty) pool = part;
  }
  return pool[random.nextInt(pool.length)];
}

/// What Kevin does at one moment of an act.
class Show {
  const Show({
    this.dx = 0,
    this.move = KevinMove.idle,
    this.turn = 0,
    this.hat = KevinHat.none,
    this.hold = KevinHold.none,
    this.say,
    this.gone = false,
  });

  /// How far he is from the middle, as a part of the width.
  final double dx;
  final KevinMove move;
  final double turn;
  final KevinHat hat;
  final KevinHold hold;

  /// Words for his speech bubble, in place of the hello.
  final String? say;

  /// He is off the screen.
  final bool gone;
}

double _seg(double u, double a, double b) =>
    ((u - a) / (b - a)).clamp(0.0, 1.0);
double _smooth(double x) => x * x * (3 - 2 * x);
double _noise(int a, int b) {
  final v = math.sin(a * 127.1 + b * 311.7) * 43758.5453;
  return v - v.floorToDouble();
}

/// He steps to the side at the start of an act and back at its end.
double _aside(double u) =>
    _smooth(_seg(u, 0, 0.12)) * (1 - _smooth(_seg(u, 0.9, 1)));

/// A cheer plays one time, so a long party asks for it again and again.
KevinMove _cheers(double t) => t % 2.0 < 1.3 ? KevinMove.cheer : KevinMove.idle;

/// Where a thing that crosses the sky is, from 0 (left) to 1 (right).
double _crossing(Act a, double u) => switch (a) {
  Act.bird => _seg(u, 0.05, 0.8),
  Act.butterfly => _seg(u, 0.0, 0.9),
  Act.bat => _seg(u, 0.05, 0.9),
  Act.turkey => _seg(u, 0.0, 0.6),
  _ => 0.5,
};

/// What Kevin does [u] (0 to 1) into [a]; [t] is the same in seconds.
Show showFor(Act a, double u, double t) {
  const right = 0.9, left = -0.9;
  final follow = (_crossing(a, u) - 0.5) * 1.6;
  switch (a) {
    case Act.stroll:
      if (u < 0.25) {
        return Show(
          dx: -0.3 * _seg(u, 0, 0.25),
          move: KevinMove.walk,
          turn: left,
        );
      }
      if (u < 0.75) {
        return Show(
          dx: -0.3 + 0.6 * _seg(u, 0.25, 0.75),
          move: KevinMove.walk,
          turn: right,
        );
      }
      return Show(
        dx: 0.3 - 0.3 * _seg(u, 0.75, 1),
        move: KevinMove.walk,
        turn: left,
      );
    case Act.nap:
      return Show(move: u < 0.9 ? KevinMove.nap : KevinMove.stretch);
    case Act.juggle:
      return Show(move: u < 0.88 ? KevinMove.juggle : KevinMove.cheer);
    case Act.peek:
      if (u < 0.3) {
        return Show(
          dx: 0.9 * _smooth(_seg(u, 0, 0.3)),
          move: KevinMove.walk,
          turn: right,
        );
      }
      if (u < 0.4) return const Show(dx: -0.9, gone: true);
      if (u < 0.5) {
        return Show(
          dx: -0.9 + 0.36 * _smooth(_seg(u, 0.4, 0.5)),
          move: KevinMove.walk,
          turn: 0.5,
        );
      }
      if (u < 0.72) {
        return const Show(dx: -0.54, move: KevinMove.wave, turn: 0.5);
      }
      return Show(
        dx: -0.54 * (1 - _smooth(_seg(u, 0.72, 1))),
        move: KevinMove.walk,
        turn: right,
      );
    case Act.spin:
      if (u < 0.4) return const Show(move: KevinMove.stretch);
      return Show(
        move: u < 0.75 ? KevinMove.idle : KevinMove.cheer,
        turn: 2 * math.pi * _smooth(_seg(u, 0.4, 0.75)),
      );
    case Act.bird:
      return Show(
        turn: follow,
        move: u > 0.8 ? KevinMove.wave : KevinMove.idle,
      );
    case Act.butterfly:
      return Show(
        turn: follow,
        move: u > 0.4 && u < 0.6 ? KevinMove.hop : KevinMove.idle,
      );
    case Act.shootingStar:
      return Show(
        turn: 0.5 * _seg(u, 0.1, 0.3) * (1 - _seg(u, 0.8, 1)),
        move: u > 0.6 ? KevinMove.cheer : KevinMove.idle,
      );

    case Act.splash:
      // He goes to the puddle, jumps in it, and comes back.
      if (u < 0.25) {
        return Show(
          dx: 0.2 * _smooth(_seg(u, 0, 0.25)),
          move: KevinMove.walk,
          turn: right,
        );
      }
      if (u < 0.8) return const Show(dx: 0.2, move: KevinMove.hop);
      return Show(
        dx: 0.2 * (1 - _smooth(_seg(u, 0.8, 1))),
        move: KevinMove.walk,
        turn: left,
      );
    case Act.snowman:
      return Show(
        dx: -0.12 * _aside(u),
        turn: 0.7 * _aside(u),
        move: u > 0.15 && u < 0.75
            ? KevinMove.drum
            : u >= 0.78 && u < 0.92
            ? KevinMove.cheer
            : KevinMove.idle,
      );

    case Act.newYearFireworks || Act.julyFireworks:
      return Show(
        move: u > 0.2 ? _cheers(t) : KevinMove.idle,
        hat: a == Act.newYearFireworks ? KevinHat.party : KevinHat.none,
      );
    case Act.newYearConfetti:
      return Show(move: _cheers(t), hat: KevinHat.party);
    case Act.newYearCount:
      return Show(
        hat: KevinHat.party,
        move: u < 0.6 ? KevinMove.drum : _cheers(t),
        say: u < 0.2
            ? '3...'
            : u < 0.4
            ? '2...'
            : u < 0.6
            ? '1...'
            : 'Happy New Year!',
      );

    case Act.valentineHearts:
      return const Show(move: KevinMove.dance);
    case Act.valentineHug:
      return Show(
        hold: u > 0.1 && u < 0.92 ? KevinHold.bigHeart : KevinHold.none,
      );
    case Act.valentineKiss:
      return Show(move: u > 0.1 && u < 0.5 ? KevinMove.wave : KevinMove.idle);

    case Act.cloverFind:
      final has = u >= 0.45;
      return Show(
        hat: KevinHat.green,
        dx: u < 0.85
            ? 0.22 * _smooth(_seg(u, 0.05, 0.4))
            : 0.22 * (1 - _smooth(_seg(u, 0.85, 1))),
        turn: u < 0.4
            ? right
            : u < 0.85
            ? 0
            : left,
        move: u < 0.4 || u >= 0.85
            ? KevinMove.walk
            : u > 0.55
            ? KevinMove.hop
            : KevinMove.idle,
        hold: has ? KevinHold.clover : KevinHold.none,
      );
    case Act.rainbow:
      return Show(
        hat: KevinHat.green,
        turn: -0.6 + 1.2 * _seg(u, 0, 0.5),
        move: u > 0.55 ? _cheers(t) : KevinMove.idle,
      );
    case Act.goldCoins:
      return Show(
        hat: KevinHat.green,
        hold: KevinHold.coins,
        move: u < 0.88 ? KevinMove.juggle : KevinMove.cheer,
      );

    case Act.easterStone:
      // He sees the stone move, runs away from it, and comes back to look.
      if (u < 0.15) return Show(turn: -0.6 * _seg(u, 0, 0.1));
      if (u < 0.45) {
        return Show(
          dx: 0.9 * _seg(u, 0.15, 0.45),
          move: KevinMove.walk,
          turn: right,
        );
      }
      if (u < 0.62) return const Show(dx: 0.9, gone: true);
      if (u < 0.82) {
        return Show(
          dx: 0.9 * (1 - _smooth(_seg(u, 0.62, 0.82))),
          move: KevinMove.walk,
          turn: left,
        );
      }
      return const Show(move: KevinMove.cheer, turn: -0.5);
    case Act.easterRisen:
      return Show(
        turn: -0.5 * (1 - _seg(u, 0.3, 0.45)),
        move: u > 0.4 ? _cheers(t) : KevinMove.idle,
        say: u > 0.4 ? 'He is risen!' : null,
      );
    case Act.easterEggs:
      if (u < 0.25) {
        return Show(
          dx: -0.24 * _smooth(_seg(u, 0, 0.25)),
          move: KevinMove.walk,
          turn: left,
        );
      }
      if (u < 0.32) return const Show(dx: -0.24, move: KevinMove.hop);
      if (u < 0.68) {
        return Show(
          dx: -0.24 + 0.48 * _smooth(_seg(u, 0.32, 0.68)),
          move: KevinMove.walk,
          turn: right,
        );
      }
      if (u < 0.85) return Show(dx: 0.24, move: _cheers(t - 0.68 * 12));
      return Show(
        dx: 0.24 * (1 - _smooth(_seg(u, 0.85, 1))),
        move: KevinMove.walk,
        turn: left,
      );

    case Act.sparkler:
      return Show(
        hold: u < 0.92 ? KevinHold.sparkler : KevinHold.none,
        turn: 0.4 * math.sin(t * 1.5),
      );
    case Act.march:
      return Show(
        dx: 0.24 * math.sin(2 * math.pi * u),
        turn: math.cos(2 * math.pi * u) > 0 ? 0.7 : -0.7,
        move: KevinMove.drum,
        hold: KevinHold.flag,
      );

    case Act.ghost:
      final on = u > 0.12 && u < 0.8;
      return Show(
        hat: on ? KevinHat.sheet : KevinHat.none,
        move: on
            ? KevinMove.dance
            : u >= 0.8
            ? KevinMove.cheer
            : KevinMove.idle,
        say: u > 0.2 && u < 0.6 ? 'Boo!' : null,
      );
    case Act.pumpkin:
      return Show(
        dx: -0.12 * _aside(u),
        turn: 0.6 * _aside(u),
        move: u > 0.45 && u < 0.62 ? KevinMove.hop : KevinMove.idle,
      );
    case Act.bat:
      return Show(hat: KevinHat.witch, turn: follow);

    case Act.pie:
      if (u < 0.2) {
        return Show(
          dx: -0.9 * _smooth(_seg(u, 0, 0.2)),
          move: KevinMove.walk,
          turn: left,
        );
      }
      if (u < 0.3) return const Show(dx: -0.9, gone: true);
      if (u < 0.6) {
        return Show(
          dx: -0.9 * (1 - _smooth(_seg(u, 0.3, 0.6))),
          move: KevinMove.walk,
          turn: right,
          hold: KevinHold.pie,
        );
      }
      return Show(
        hold: u < 0.94 ? KevinHold.pie : KevinHold.none,
        say: 'Mmm, pie!',
      );
    case Act.leaves:
      return Show(
        move: u > 0.3 && u < 0.6
            ? KevinMove.hop
            : u >= 0.65
            ? _cheers(t - 0.65 * 9)
            : KevinMove.idle,
        hold: u > 0.6 && u < 0.94 ? KevinHold.leaf : KevinHold.none,
      );
    case Act.turkey:
      // The turkey goes by. He looks at it, goes after it, and comes back.
      if (u < 0.34) return Show(turn: follow.clamp(-0.9, 0.9).toDouble());
      if (u < 0.62) {
        return Show(
          dx: 0.9 * _seg(u, 0.34, 0.62),
          move: KevinMove.walk,
          turn: right,
        );
      }
      if (u < 0.72) return const Show(dx: 0.9, gone: true);
      return Show(
        dx: 0.9 * (1 - _smooth(_seg(u, 0.72, 1))),
        move: KevinMove.walk,
        turn: left,
      );

    case Act.snow:
      return Show(
        move: u > 0.3 && u < 0.7
            ? KevinMove.hop
            : u >= 0.75
            ? KevinMove.cheer
            : KevinMove.idle,
      );
    case Act.tree:
      return Show(
        dx: -0.12 * _aside(u),
        turn: 0.7 * _aside(u),
        move: u > 0.2 && u < 0.8
            ? KevinMove.dance
            : u >= 0.8 && u < 0.95
            ? KevinMove.cheer
            : KevinMove.idle,
      );
    case Act.present:
      return Show(
        hat: KevinHat.santa,
        dx: -0.12 * _aside(u),
        turn: 0.6 * _aside(u),
        move: u > 0.15 && u < 0.55
            ? KevinMove.drum
            : u >= 0.58
            ? _cheers(t - 0.58 * 9)
            : KevinMove.idle,
      );
  }
}

/// The top of the hill at [x].
double hillY(double x, Size size) {
  final rx = size.width / 2 + 50, cy = size.height + 109;
  final d = ((x - size.width / 2) / rx).clamp(-1.0, 1.0);
  return cy - 221 * math.sqrt(1 - d * d);
}

/// Where a thing on the hill stands at [x].
double groundY(double x, Size size) =>
    math.min(hillY(x, size) + 42, size.height - 12);

/// How many small things (stars, drops, flakes) a sky of this width gets.
/// [base] is right for a phone; a tablet is wider and needs more.
int _many(int base, Size size) =>
    (base * math.max(1.0, size.width / 390)).round();

enum Layer { sky, ground, front }

/// The parts of the scene. The sky is behind the hill, the ground is on the
/// hill behind Kevin, and the front is before him.
class ScenePainter extends CustomPainter {
  ScenePainter(
    this.layer,
    this.sky,
    this.clock,
    this.hill, {
    this.act,
    this.u = 0,
    this.t = 0,
    this.darkTheme = false,
    this.weather,
    this.dry,
    this.kevinX = 0,
  });
  final Layer layer;
  final Sky sky;

  /// Seconds since the screen opened. Clouds and stars move with it.
  final double clock;
  final Color hill;
  final Act? act;
  final double u, t;
  final bool darkTheme;
  final WeatherSky? weather;

  /// The middle of Kevin's umbrella, when he has one: no rain falls under it.
  final double? dry;

  /// Where Kevin stands.
  final double kevinX;

  bool get _grey => const {
    WeatherSky.cloudy,
    WeatherSky.rain,
    WeatherSky.storm,
    WeatherSky.snow,
    WeatherSky.fog,
  }.contains(weather);

  static const ink = Color(0xFFB5573A);
  static const red = Color(0xFFE5484D), deepRed = Color(0xFFA32A2E);
  static const gold = Color(0xFFF2B544), teal = Color(0xFF3BA99C);
  static const green = Color(0xFF2E9E5B), deepGreen = Color(0xFF1F6E3F);
  static const rock = Color(0xFFB9A48F), rockEdge = Color(0xFF7D6A58);

  static Paint _f(Color c) => Paint()..color = c;
  static Paint _line(Color c, [double w = 3]) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    switch (layer) {
      case Layer.sky:
        _sky(canvas, size);
      case Layer.ground:
        canvas.drawOval(
          Rect.fromLTRB(
            -50,
            size.height - 112,
            size.width + 50,
            size.height + 330,
          ),
          _f(hill),
        );
        _ground(canvas, size);
      case Layer.front:
        _front(canvas, size);
    }
    canvas.restore();
  }

  // ---------------------------------------------------------------- sky

  void _sky(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [sky.top, sky.bottom],
          stops: const [0.2, 0.72],
        ).createShader(Offset.zero & size),
    );
    // Behind clouds the sun and the moon are weak, and there are no stars.
    final dim =
        (darkTheme ? 0.55 : 1.0) *
        (!_grey
            ? 1
            : weather == WeatherSky.cloudy || weather == WeatherSky.fog
            ? 0.45
            : 0);
    if (sky.dark) {
      for (var i = 0; i < (_grey ? 0 : _many(16, size)); i++) {
        final at = Offset(w * _noise(i, 1), 92 + 100 * _noise(i, 2));
        final glow = 0.45 + 0.4 * math.sin(clock * (0.6 + _noise(i, 3)) + i);
        canvas.drawCircle(
          at,
          1.2 + 1.4 * _noise(i, 4),
          _f(Colors.white.withValues(alpha: glow)),
        );
      }
      final part = ((sky.hour + 4) % 24) / 9;
      final at = _inSky(part, w, 150, 38);
      canvas.drawCircle(
        at,
        17,
        _f(const Color(0xFFFFF4D6).withValues(alpha: dim)),
      );
      canvas.drawCircle(at.translate(7, -5), 14, _f(sky.top));
    } else {
      // The sun: low in the morning and the evening, high at noon. In the
      // act with the sunrise there is only that sun.
      if (act != Act.easterRisen) {
        final at = _inSky((sky.hour - 5) / 15, w, 176, 66);
        canvas.drawCircle(
          at,
          30,
          _f(const Color(0xFFFFD27A).withValues(alpha: 0.28 * dim)),
        );
        canvas.drawCircle(
          at,
          19,
          _f(const Color(0xFFFFC857).withValues(alpha: dim)),
        );
      }
      for (var i = 0; i < (_grey ? 0 : _many(2, size)); i++) {
        final x =
            (clock * (5 + 3 * (i % 3)) + (w + 120) * _noise(i, 6)) % (w + 120) -
            60;
        _cloud(
          canvas,
          Offset(x, 112 + 30.0 * (i % 2)),
          0.8 + 0.3 * (i % 2),
          Colors.white.withValues(alpha: darkTheme ? 0.10 : 0.85),
        );
      }
    }
    if (_grey) {
      var color = switch (weather) {
        WeatherSky.rain => const Color(0xFF9EA8B6),
        WeatherSky.storm => const Color(0xFF6E7686),
        _ => const Color(0xFFF4F6F9),
      };
      if (darkTheme || sky.dark) {
        color = Color.lerp(color, const Color(0xFF15182A), 0.55)!;
      }
      for (var i = 0; i < _many(6, size); i++) {
        final x =
            (clock * (4 + 2 * i) + (w + 160) * _noise(i, 7)) % (w + 160) - 80;
        _cloud(
          canvas,
          Offset(x, 100 + 15.0 * (i % 3)),
          1.0 + 0.5 * _noise(i, 8),
          color.withValues(alpha: 0.95),
        );
      }
      // A storm: now and then there is a flash.
      final beat = clock % 6;
      if (weather == WeatherSky.storm && beat < 0.2 && clock > 1) {
        canvas.drawRect(
          Offset.zero & size,
          _f(Colors.white.withValues(alpha: 0.22)),
        );
        final x = w * (0.15 + 0.7 * _noise((clock / 6).floor(), 5));
        canvas.drawPath(
          Path()
            ..moveTo(x, 104)
            ..lineTo(x - 12, 138)
            ..lineTo(x + 4, 138)
            ..lineTo(x - 10, 176),
          _line(const Color(0xFFFFF3B0), 4.5),
        );
      }
    }
    if (act == null) return;
    switch (act!) {
      case Act.shootingStar:
        final p = _seg(u, 0.1, 0.45);
        if (p > 0 && p < 1) {
          final at = Offset(w * (0.1 + 0.8 * p), 96 + 60 * p);
          canvas.drawLine(
            at.translate(-46, -34),
            at,
            _line(Colors.white.withValues(alpha: 0.7), 2.5),
          );
          canvas.drawCircle(at, 3.5, _f(Colors.white));
        }
      case Act.newYearFireworks || Act.newYearCount:
        if (act == Act.newYearFireworks || u >= 0.6) {
          _fireworks(canvas, size, const [
            gold,
            Color(0xFFF0603F),
            teal,
            Color(0xFF9B6BD3),
          ], act == Act.newYearCount ? 0.6 : 0);
        }
      case Act.julyFireworks:
        _fireworks(canvas, size, const [
          Color(0xFFD7263D),
          Color(0xFF1B4F9C),
          Color(0xFF6FA8E8),
        ], 0);
      case Act.rainbow:
        const bands = [
          Color(0xFFE5484D),
          Color(0xFFF08A24),
          Color(0xFFF2C94C),
          Color(0xFF2E9E5B),
          Color(0xFF3B82C4),
          Color(0xFF8E5BB5),
        ];
        final grow = _smooth(_seg(u, 0, 0.5)), fade = 1 - _seg(u, 0.9, 1);
        for (var i = 0; i < bands.length; i++) {
          final r = w * 0.44 - i * 7;
          canvas.drawArc(
            Rect.fromCircle(center: Offset(w / 2, h - 60), radius: r),
            math.pi,
            math.pi * grow,
            false,
            _line(bands[i].withValues(alpha: 0.85 * fade), 7.5),
          );
        }
      case Act.easterRisen:
        // The sun comes up behind the hill, with rays.
        final up = _smooth(_seg(u, 0.05, 0.5)), fade = 1 - _seg(u, 0.93, 1);
        final at = Offset(w * 0.2, h - 96 - 74 * up);
        for (var i = 0; i < 14; i++) {
          final a = i * math.pi / 7 + clock * 0.25;
          final dir = Offset(math.cos(a), math.sin(a));
          canvas.drawLine(
            at + dir * 44,
            at + dir * (60 + 46 * up),
            _line(
              const Color(0xFFFFC857).withValues(alpha: 0.75 * up * fade),
              6,
            ),
          );
        }
        canvas.drawCircle(
          at,
          52,
          _f(const Color(0xFFFFE08A).withValues(alpha: 0.45 * fade)),
        );
        canvas.drawCircle(
          at,
          36,
          _f(const Color(0xFFFFC857).withValues(alpha: fade)),
        );
      default:
        break;
    }
  }

  /// Where the sun or the moon is, [part] (0 to 1) into its time. It goes
  /// up on the left and comes down on the right. Kevin and his words fill
  /// the middle, so it does not go there.
  static Offset _inSky(double part, double w, double low, double rise) =>
      Offset(
        w * (part < 0.5 ? 0.08 + 0.24 * part : 0.68 + 0.24 * part),
        low - rise * math.sin(math.pi * part),
      );

  void _cloud(Canvas canvas, Offset at, double scale, Color color) {
    final paint = _f(color);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: at.translate(0, 6 * scale),
          width: 70 * scale,
          height: 18 * scale,
        ),
        Radius.circular(9 * scale),
      ),
      paint,
    );
    canvas.drawCircle(at.translate(-12 * scale, 0), 13 * scale, paint);
    canvas.drawCircle(at.translate(10 * scale, -4 * scale), 16 * scale, paint);
  }

  void _fireworks(Canvas canvas, Size size, List<Color> colors, double from) {
    const spots = [0.16, 0.84, 0.3, 0.72, 0.12, 0.88];
    for (var i = 0; i < spots.length; i++) {
      final start = from + (1 - from) * (0.04 + 0.15 * i);
      final p = _seg(u, start, start + 0.22);
      if (p <= 0 || p >= 1) continue;
      final at = Offset(size.width * spots[i], 118 + 36 * _noise(i, 9));
      final color = colors[i % colors.length];
      final r = 46 * (1 - (1 - p) * (1 - p));
      for (var k = 0; k < 14; k++) {
        final a = k * math.pi / 7;
        final dir = Offset(math.cos(a), math.sin(a));
        canvas.drawLine(
          at + dir * (r * 0.55),
          at + dir * r,
          _line(color.withValues(alpha: 1 - p), 3.5),
        );
      }
      canvas.drawCircle(at, 5 * (1 - p), _f(color.withValues(alpha: 1 - p)));
    }
  }

  // ------------------------------------------------------------- ground

  void _ground(Canvas canvas, Size size) {
    if (act == null) return;
    final w = size.width;
    final fade = _seg(u, 0, 0.06) * (1 - _seg(u, 0.94, 1));
    switch (act!) {
      case Act.splash:
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(w * 0.7, size.height - 30),
            width: 150,
            height: 22,
          ),
          _f(const Color(0xFF9DB8D6).withValues(alpha: 0.9 * fade)),
        );
      case Act.snowman:
        _snowman(canvas, size, fade);
      case Act.easterStone:
        // The stone goes away from the door of the tomb and off the screen.
        final roll = _seg(u, 0.15, 0.6);
        final x = w * 0.17 + (w * 0.92 + 60) * roll;
        _tomb(canvas, size, fade, light: _seg(u, 0.6, 0.85));
        _stone(
          canvas,
          Offset(x, groundY(x, size) - 30),
          roll * 14,
          u < 0.15 ? 2.5 * math.sin(t * 30) : 0,
          fade,
        );
      case Act.easterRisen:
        _tomb(canvas, size, fade, light: 1);
        final x = w * 0.17 + 62;
        _stone(canvas, Offset(x, groundY(x, size) - 26), 0, 0, fade);
      case Act.cloverFind:
        if (u < 0.45) {
          final at = Offset(w * 0.93, groundY(w * 0.93, size));
          canvas.drawLine(
            at,
            at.translate(0, -16),
            _line(deepGreen.withValues(alpha: fade), 3),
          );
          for (final d in const [
            Offset(-5, -5),
            Offset(5, -5),
            Offset(-5, 5),
            Offset(5, 5),
          ]) {
            canvas.drawCircle(
              at.translate(0, -20) + d,
              6.5,
              _f(green.withValues(alpha: fade)),
            );
          }
        }
      case Act.pumpkin:
        _pumpkin(
          canvas,
          size,
          _seg(u, 0.45, 0.5) * (1 - _seg(u, 0.9, 0.94)),
          fade,
        );
      case Act.tree:
        _tree(canvas, size, fade);
      case Act.present:
        _present(canvas, size, fade);
      default:
        break;
    }
  }

  void _snowman(Canvas canvas, Size size, double alpha) {
    final x = size.width * 0.84, y = groundY(x, size);
    final white = _f(Colors.white.withValues(alpha: alpha));
    final edge = _line(const Color(0xFFAFC0D4).withValues(alpha: alpha), 2.5);
    // Three balls, one after the other, from the ground up.
    const balls = [(22.0, 24.0, 0.15), (58.0, 17.0, 0.38), (84.0, 12.0, 0.58)];
    for (final (up, r, from) in balls) {
      final grow = _smooth(_seg(u, from, from + 0.18));
      if (grow <= 0) continue;
      canvas.drawCircle(Offset(x, y - up), r * grow, white);
      canvas.drawCircle(Offset(x, y - up), r * grow, edge);
    }
    final face = _seg(u, 0.76, 0.8) * alpha;
    if (face > 0) {
      final dark = _f(const Color(0xFF3B2219).withValues(alpha: face));
      canvas.drawCircle(Offset(x - 4, y - 87), 1.8, dark);
      canvas.drawCircle(Offset(x + 4, y - 87), 1.8, dark);
      canvas.drawCircle(Offset(x, y - 62), 2, dark);
      canvas.drawCircle(Offset(x, y - 53), 2, dark);
      canvas.drawPath(
        Path()
          ..moveTo(x, y - 84)
          ..lineTo(x + 13, y - 81)
          ..lineTo(x, y - 79)
          ..close(),
        _f(const Color(0xFFF08A24).withValues(alpha: face)),
      );
      final stick = _line(const Color(0xFF8A5A3A).withValues(alpha: face), 2.5);
      canvas.drawLine(Offset(x - 15, y - 60), Offset(x - 32, y - 72), stick);
      canvas.drawLine(Offset(x + 15, y - 60), Offset(x + 32, y - 72), stick);
    }
  }

  void _tomb(Canvas canvas, Size size, double alpha, {double light = 0}) {
    final x = size.width * 0.17, y = groundY(x, size);
    final mound = Rect.fromCenter(
      center: Offset(x, y),
      width: 128,
      height: 176,
    );
    canvas.drawArc(
      mound,
      math.pi,
      math.pi,
      true,
      _f(rock.withValues(alpha: alpha)),
    );
    canvas.drawArc(
      mound,
      math.pi,
      math.pi,
      false,
      _line(rockEdge.withValues(alpha: alpha), 3.5),
    );
    final door = Path()
      ..moveTo(x - 24, y)
      ..lineTo(x - 24, y - 30)
      ..arcToPoint(Offset(x + 24, y - 30), radius: const Radius.circular(24))
      ..lineTo(x + 24, y)
      ..close();
    canvas.drawPath(door, _f(const Color(0xFF4A3A30).withValues(alpha: alpha)));
    if (light > 0) {
      canvas.drawPath(
        door,
        _f(const Color(0xFFFFE9A8).withValues(alpha: 0.95 * light * alpha)),
      );
    }
  }

  void _stone(
    Canvas canvas,
    Offset at,
    double angle,
    double shake,
    double alpha,
  ) {
    canvas.save();
    canvas.translate(at.dx + shake, at.dy);
    canvas.rotate(angle);
    canvas.drawCircle(
      Offset.zero,
      30,
      _f(const Color(0xFFA39584).withValues(alpha: alpha)),
    );
    canvas.drawCircle(
      Offset.zero,
      30,
      _line(rockEdge.withValues(alpha: alpha), 3.5),
    );
    // Two marks, so that you can see it turn.
    canvas.drawLine(
      const Offset(-14, -6),
      const Offset(-4, -14),
      _line(rockEdge.withValues(alpha: 0.7 * alpha), 3),
    );
    canvas.drawLine(
      const Offset(6, 12),
      const Offset(16, 4),
      _line(rockEdge.withValues(alpha: 0.7 * alpha), 3),
    );
    canvas.restore();
  }

  void _egg(
    Canvas canvas,
    Size size,
    double x,
    double out,
    double pop,
    Color color,
    double alpha,
  ) {
    final y = size.height - 8;
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(x - 24, 0, x + 24, y));
    final egg = Rect.fromCenter(
      center: Offset(x, y - 34 * out + 17 - pop),
      width: 26,
      height: 34,
    );
    canvas.drawOval(egg, _f(color.withValues(alpha: alpha)));
    canvas.save();
    canvas.clipPath(Path()..addOval(egg));
    for (final dy in const [-6.0, 4.0]) {
      canvas.drawLine(
        Offset(egg.left, egg.center.dy + dy),
        Offset(egg.right, egg.center.dy + dy),
        _line(Colors.white.withValues(alpha: 0.85 * alpha), 3),
      );
    }
    canvas.restore();
    canvas.drawOval(egg, _line(ink.withValues(alpha: 0.6 * alpha), 2.5));
    canvas.restore();
  }

  void _pumpkin(Canvas canvas, Size size, double lit, double alpha) {
    final x = size.width * 0.82, y = groundY(x, size) - 24;
    const orange = Color(0xFFF08A24), deep = Color(0xFFB85C0E);
    if (lit > 0) {
      canvas.drawCircle(
        Offset(x, y),
        52,
        _f(const Color(0xFFFFD27A).withValues(alpha: 0.4 * lit * alpha)),
      );
    }
    canvas.drawRect(
      Rect.fromCenter(center: Offset(x, y - 26), width: 7, height: 12),
      _f(deepGreen.withValues(alpha: alpha)),
    );
    for (final dx in const [-15.0, 15.0, 0.0]) {
      final lobe = Rect.fromCenter(
        center: Offset(x + dx, y),
        width: 34,
        height: 46,
      );
      canvas.drawOval(lobe, _f(orange.withValues(alpha: alpha)));
      canvas.drawOval(lobe, _line(deep.withValues(alpha: alpha), 2.5));
    }
    final face = _f(
      Color.lerp(
        const Color(0xFF5A2E0A),
        const Color(0xFFFFE27A),
        lit,
      )!.withValues(alpha: alpha),
    );
    for (final dx in const [-11.0, 11.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(x + dx - 6, y - 3)
          ..lineTo(x + dx + 6, y - 3)
          ..lineTo(x + dx, y - 13)
          ..close(),
        face,
      );
    }
    canvas.drawPath(
      Path()
        ..moveTo(x - 14, y + 6)
        ..lineTo(x - 6, y + 11)
        ..lineTo(x, y + 6)
        ..lineTo(x + 6, y + 11)
        ..lineTo(x + 14, y + 6)
        ..quadraticBezierTo(x, y + 22, x - 14, y + 6)
        ..close(),
      face,
    );
  }

  void _tree(Canvas canvas, Size size, double alpha) {
    final x = size.width * 0.84, y = groundY(x, size);
    canvas.drawRect(
      Rect.fromLTWH(x - 6, y - 16, 12, 16),
      _f(const Color(0xFF8A5A3A).withValues(alpha: alpha)),
    );
    for (var i = 0; i < 3; i++) {
      final half = 38.0 - 9 * i, base = y - 14 - 26.0 * i;
      final part = Path()
        ..moveTo(x - half, base)
        ..lineTo(x + half, base)
        ..lineTo(x, base - 40)
        ..close();
      canvas.drawPath(part, _f(green.withValues(alpha: alpha)));
      canvas.drawPath(part, _line(deepGreen.withValues(alpha: alpha), 2.5));
    }
    const balls = [
      (-20.0, -22.0),
      (14.0, -26.0),
      (-4.0, -36.0),
      (-14.0, -50.0),
      (12.0, -54.0),
      (0.0, -66.0),
      (-8.0, -80.0),
      (7.0, -84.0),
    ];
    const colors = [red, gold, Color(0xFF6FA8E8)];
    final hung = (_seg(u, 0.2, 0.8) * balls.length).floor();
    for (var i = 0; i < hung; i++) {
      canvas.drawCircle(
        Offset(x + balls[i].$1, y + balls[i].$2),
        4.5,
        _f(colors[i % 3].withValues(alpha: alpha)),
      );
    }
    final star = _seg(u, 0.8, 0.86);
    if (star > 0) {
      final at = Offset(x, y - 108);
      canvas.drawCircle(
        at,
        16,
        _f(gold.withValues(alpha: 0.35 * star * alpha)),
      );
      canvas.drawPath(
        _starPath(at, 9),
        _f(gold.withValues(alpha: star * alpha)),
      );
    }
  }

  void _present(Canvas canvas, Size size, double alpha) {
    final x = size.width * 0.82, y = groundY(x, size);
    final open = _smooth(_seg(u, 0.55, 0.65));
    final box = Rect.fromLTWH(x - 24, y - 34, 48, 34);
    canvas.drawRect(box, _f(red.withValues(alpha: alpha)));
    canvas.drawRect(
      Rect.fromLTWH(x - 5, y - 34, 10, 34),
      _f(Colors.white.withValues(alpha: alpha)),
    );
    canvas.drawRect(box, _line(deepRed.withValues(alpha: alpha), 2.5));
    canvas.save();
    canvas.translate(x, y - 34 - 26 * open);
    canvas.rotate(0.3 * open);
    final lid = Rect.fromLTWH(-29, -12, 58, 12);
    canvas.drawRect(lid, _f(red.withValues(alpha: alpha)));
    canvas.drawRect(
      Rect.fromLTWH(-5, lid.top, 10, 12),
      _f(Colors.white.withValues(alpha: alpha)),
    );
    canvas.drawRect(lid, _line(deepRed.withValues(alpha: alpha), 2.5));
    canvas.restore();
    final burst = _seg(u, 0.58, 0.9);
    if (burst > 0 && burst < 1) {
      for (var i = 0; i < 7; i++) {
        final a = -math.pi * (0.15 + 0.7 * i / 6);
        final at =
            Offset(x, y - 44) +
            Offset(math.cos(a), math.sin(a)) * (26 + 60 * burst);
        canvas.drawPath(
          _starPath(at, 6),
          _f((i.isEven ? gold : teal).withValues(alpha: (1 - burst) * alpha)),
        );
      }
    }
  }

  static Path _starPath(Offset c, double r) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5, d = i.isEven ? r : r * 0.45;
      final at = c + Offset(math.cos(a), math.sin(a)) * d;
      if (i == 0) {
        path.moveTo(at.dx, at.dy);
      } else {
        path.lineTo(at.dx, at.dy);
      }
    }
    return path..close();
  }

  // -------------------------------------------------------------- front

  /// What comes down from the sky, or goes through it.
  void _weatherFront(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final onDark = sky.dark || darkTheme;
    switch (weather) {
      case WeatherSky.rain || WeatherSky.storm:
        final drop = _line(
          (onDark ? const Color(0xFFB7CCE4) : const Color(0xFF6F93BA))
              .withValues(alpha: 0.8),
          2,
        );
        for (
          var i = 0;
          i < _many(weather == WeatherSky.storm ? 90 : 60, size);
          i++
        ) {
          final y =
              (clock * (430 + 170 * _noise(i, 2)) + 2 * h * _noise(i, 3)) %
                  (h + 40) -
              20;
          final x = (w + 80) * _noise(i, 1) - 0.2 * y;
          if (dry != null && (x - dry!).abs() < 66 && y > 106) continue;
          canvas.drawLine(Offset(x, y), Offset(x - 3, y + 14), drop);
        }
      case WeatherSky.snow:
        _snowfall(canvas, size, clock, 1);
      case WeatherSky.fog:
        for (var i = 0; i < 3; i++) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset(
                  w / 2 + 50 * math.sin(clock * 0.2 + i * 2.1),
                  128 + 44.0 * i,
                ),
                width: w * 1.3,
                height: 28,
              ),
              const Radius.circular(14),
            ),
            Paint()
              ..color = Colors.white.withValues(alpha: onDark ? 0.12 : 0.42)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
          );
        }
      case WeatherSky.wind:
        for (var i = 0; i < 5; i++) {
          final p = (clock * (0.45 + 0.25 * _noise(i, 1)) + _noise(i, 2)) % 1;
          final x = -90 + (w + 180) * p, y = 104 + 36.0 * i;
          canvas.drawPath(
            Path()
              ..moveTo(x, y)
              ..quadraticBezierTo(x + 32, y - 9, x + 64, y)
              ..quadraticBezierTo(x + 80, y + 6, x + 72, y - 7),
            _line(
              (onDark ? Colors.white : const Color(0xFF9AAABC)).withValues(
                alpha: 0.75 * math.sin(math.pi * p),
              ),
              3,
            ),
          );
        }
      default:
        break;
    }
  }

  void _snowfall(Canvas canvas, Size size, double time, double alpha) {
    final white = sky.dark || darkTheme;
    for (var i = 0; i < _many(44, size); i++) {
      final y =
          (time * (26 + 30 * _noise(i, 2)) + size.height * _noise(i, 3)) %
              (size.height + 20) -
          10;
      final at = Offset(
        size.width * _noise(i, 1) + 9 * math.sin(time * 1.4 + i),
        y,
      );
      canvas.drawCircle(
        at,
        2.2 + 2.4 * _noise(i, 4),
        _f(
          (white ? Colors.white : const Color(0xFFBCD6EC)).withValues(
            alpha: alpha,
          ),
        ),
      );
    }
  }

  void _front(Canvas canvas, Size size) {
    _weatherFront(canvas, size);
    if (act == null) return;
    final w = size.width, h = size.height;
    final fade = _seg(u, 0, 0.1) * (1 - _seg(u, 0.88, 1));
    final cross = _crossing(act!, u);
    switch (act!) {
      case Act.splash:
        // Each time he lands, water flies to both sides.
        if (u >= 0.25 && u < 0.8) {
          final q = (t * 6 / math.pi) % 1;
          for (final side in const [-1.0, 1.0]) {
            for (var i = 0; i < 4; i++) {
              final far = (34 + 22 * i) * q + 30;
              canvas.drawCircle(
                Offset(
                  kevinX + side * far,
                  h - 34 - (26 + 8 * i) * math.sin(math.pi * q),
                ),
                3.2,
                _f(const Color(0xFF7FA3C7).withValues(alpha: 1 - q)),
              );
            }
          }
        }
      case Act.bird:
        if (cross > 0 && cross < 1) {
          final at = Offset(
            -30 + (w + 60) * cross,
            118 + 14 * math.sin(cross * 9),
          );
          final flap = 9 * math.sin(t * 11);
          canvas.drawPath(
            Path()
              ..moveTo(at.dx - 16, at.dy - flap)
              ..quadraticBezierTo(at.dx - 7, at.dy - 8, at.dx, at.dy)
              ..quadraticBezierTo(
                at.dx + 7,
                at.dy - 8,
                at.dx + 16,
                at.dy - flap,
              ),
            _line(sky.dark ? Colors.white70 : const Color(0xFF7A5A4C), 3.5),
          );
        }
      case Act.butterfly:
        if (cross > 0 && cross < 1) {
          final at = Offset(
            -20 + (w + 40) * cross,
            150 + 26 * math.sin(cross * 14) + 8 * math.sin(t * 5),
          );
          final wing = 4 + 8 * math.sin(t * 16).abs();
          for (final side in const [-1.0, 1.0]) {
            canvas.drawOval(
              Rect.fromCenter(
                center: at.translate(side * wing / 2, -3),
                width: wing,
                height: 16,
              ),
              _f(const Color(0xFFE58BB5)),
            );
            canvas.drawOval(
              Rect.fromCenter(
                center: at.translate(side * wing / 2.4, 7),
                width: wing * 0.8,
                height: 10,
              ),
              _f(const Color(0xFF9B6BD3)),
            );
          }
          canvas.drawLine(
            at.translate(0, -8),
            at.translate(0, 10),
            _line(const Color(0xFF3B2219), 2.5),
          );
        }
      case Act.bat:
        if (cross > 0 && cross < 1) {
          final at = Offset(
            -30 + (w + 60) * cross,
            124 + 22 * math.sin(cross * 16),
          );
          final flap = 10 * math.sin(t * 14);
          const dark = Color(0xFF3B2A55);
          canvas.drawPath(
            Path()
              ..moveTo(at.dx, at.dy + 4)
              ..lineTo(at.dx - 12, at.dy - 2)
              ..lineTo(at.dx - 26, at.dy - flap)
              ..lineTo(at.dx - 18, at.dy + 6)
              ..lineTo(at.dx - 9, at.dy + 3)
              ..lineTo(at.dx, at.dy + 10)
              ..lineTo(at.dx + 9, at.dy + 3)
              ..lineTo(at.dx + 18, at.dy + 6)
              ..lineTo(at.dx + 26, at.dy - flap)
              ..lineTo(at.dx + 12, at.dy - 2)
              ..close(),
            _f(dark),
          );
          canvas.drawCircle(at, 7, _f(dark));
          canvas.drawPath(
            Path()
              ..moveTo(at.dx - 6, at.dy - 4)
              ..lineTo(at.dx - 4, at.dy - 12)
              ..lineTo(at.dx, at.dy - 6)
              ..lineTo(at.dx + 4, at.dy - 12)
              ..lineTo(at.dx + 6, at.dy - 4)
              ..close(),
            _f(dark),
          );
        }
      case Act.turkey:
        if (cross > 0 && cross < 1) _turkey(canvas, size, cross);
      case Act.newYearConfetti:
        const colors = [red, gold, teal, Color(0xFF9B6BD3), Color(0xFFF0603F)];
        for (var i = 0; i < _many(40, size); i++) {
          final y =
              (t * (50 + 60 * _noise(i, 2)) + h * _noise(i, 3)) % (h + 20) - 10;
          final x = w * _noise(i, 1) + 10 * math.sin(t * 2 + i);
          canvas.save();
          canvas.translate(x, y);
          canvas.rotate(t * (2 + 3 * _noise(i, 4)) + i);
          canvas.drawRect(
            const Rect.fromLTWH(-3, -5, 6, 10),
            _f(colors[i % colors.length].withValues(alpha: fade)),
          );
          canvas.restore();
        }
      case Act.snow:
        if (weather != WeatherSky.snow) _snowfall(canvas, size, t, fade);
      case Act.leaves:
        const colors = [
          Color(0xFFE0862F),
          Color(0xFFC8472B),
          Color(0xFFE3B341),
          Color(0xFF9A5B2E),
        ];
        for (var i = 0; i < _many(14, size); i++) {
          final y =
              (t * (30 + 26 * _noise(i, 2)) + h * _noise(i, 3)) % (h + 30) - 15;
          final x = w * _noise(i, 1) + 22 * math.sin(t * 1.2 + i * 1.7);
          canvas.save();
          canvas.translate(x, y);
          canvas.rotate(0.8 * math.sin(t * 1.6 + i));
          canvas.drawPath(
            leafPath(Offset.zero, 20),
            _f(colors[i % colors.length].withValues(alpha: fade)),
          );
          canvas.restore();
        }
      case Act.valentineHearts || Act.valentineHug:
        final many = _many(act == Act.valentineHearts ? 12 : 5, size);
        for (var i = 0; i < many; i++) {
          final rise = (t * (0.18 + 0.1 * _noise(i, 2)) + _noise(i, 3)) % 1;
          final x = w * (0.08 + 0.84 * _noise(i, 1)) + 8 * math.sin(t * 2 + i);
          final at = Offset(x, groundY(x, size) - 150 * rise);
          canvas.drawPath(
            heartPath(at, 12 + 12 * _noise(i, 4)),
            _f(
              (i.isEven ? red : const Color(0xFFE58BB5)).withValues(
                alpha: math.sin(math.pi * rise) * fade,
              ),
            ),
          );
        }
      case Act.easterEggs:
        const eggs = [
          (0.1, 0.25, Color(0xFF6FA8E8)),
          (0.5, 0.5, Color(0xFFF2B544)),
          (0.9, 0.68, Color(0xFFE58BB5)),
        ];
        for (final (x, found, color) in eggs) {
          final out = _seg(u, found, found + 0.05);
          final pop = math.sin(math.pi * _seg(u, found, found + 0.12));
          _egg(canvas, size, w * x, 0.35 + 0.65 * out, 18 * pop, color, fade);
        }
      case Act.valentineKiss:
        final p = _seg(u, 0.3, 0.85);
        if (p > 0 && p < 1) {
          final at = Offset(
            w / 2 + 20 + 100 * p,
            176 - 70 * p + 8 * math.sin(p * 9),
          );
          canvas.drawPath(
            heartPath(at, 12 + 22 * p),
            _f(red.withValues(alpha: math.min(1, 3 * (1 - p)))),
          );
        }
      default:
        break;
    }
  }

  void _turkey(Canvas canvas, Size size, double cross) {
    final x = -50 + (size.width + 100) * cross;
    final y = size.height - 44 - 2.5 * math.sin(t * 12).abs();
    const brown = Color(0xFF8A5A3A), deep = Color(0xFF5E3B24);
    const feathers = [
      Color(0xFFC8472B),
      Color(0xFFE0862F),
      Color(0xFFE3B341),
      Color(0xFFE0862F),
      Color(0xFFC8472B),
    ];
    // He walks to the right: the tail is on the left.
    for (var i = 0; i < feathers.length; i++) {
      final a = math.pi * (0.5 + 0.11 * i);
      final tip = Offset(x - 8, y - 6) + Offset(math.cos(a), -math.sin(a)) * 36;
      canvas.drawLine(Offset(x - 8, y - 4), tip, _line(feathers[i], 11));
    }
    final step = 6 * math.sin(t * 12);
    canvas.drawLine(
      Offset(x - 4, y + 14),
      Offset(x - 4 + step, y + 28),
      _line(const Color(0xFFE0862F), 3),
    );
    canvas.drawLine(
      Offset(x + 6, y + 14),
      Offset(x + 6 - step, y + 28),
      _line(const Color(0xFFE0862F), 3),
    );
    final body = Rect.fromCenter(center: Offset(x, y), width: 44, height: 36);
    canvas.drawOval(body, _f(brown));
    canvas.drawOval(body, _line(deep, 2.5));
    canvas.drawLine(
      Offset(x + 16, y - 6),
      Offset(x + 24, y - 26),
      _line(brown, 9),
    );
    canvas.drawCircle(Offset(x + 25, y - 30), 8, _f(brown));
    canvas.drawCircle(Offset(x + 25, y - 30), 8, _line(deep, 2));
    canvas.drawCircle(Offset(x + 27, y - 32), 1.8, _f(const Color(0xFF2A1A16)));
    canvas.drawPath(
      Path()
        ..moveTo(x + 32, y - 31)
        ..lineTo(x + 40, y - 28)
        ..lineTo(x + 32, y - 26)
        ..close(),
      _f(const Color(0xFFE3B341)),
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(x + 31, y - 21), width: 5, height: 10),
      _f(red),
    );
  }

  @override
  bool shouldRepaint(ScenePainter old) => true;
}

/// Kevin on his hill, with what he says above him.
class KevinStage extends StatefulWidget {
  const KevinStage({
    super.key,
    required this.hello,
    required this.move,
    this.touches,
    this.frozen,
    this.at,
    this.weather,
  });

  /// What he says when no act has its own words.
  final String hello;

  /// What he does when no act plays.
  final KevinMove move;

  /// Changes each time a finger comes down on the home screen.
  final Listenable? touches;

  /// Tests and pictures: show this act at this moment (0 to 1), and no other.
  final (Act, double)? frozen;

  /// Tests and pictures: the time for the sky, in place of the clock.
  final DateTime? at;

  /// The weather at home, when the server knows it.
  final Weather? weather;

  static const height = 300.0;

  /// Seconds with no touch before the first act, and between two acts.
  static const wait = 20.0, pause = 8.0;

  /// The clock. Tests put a fixed day here.
  static DateTime Function() now = DateTime.now;

  /// Tests put a fixed list of numbers here.
  static math.Random random = math.Random();

  @override
  State<KevinStage> createState() => _StageState();
}

class _StageState extends State<KevinStage>
    with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  Duration _last = Duration.zero;
  double _clock = 0, _quiet = 0, _actT = 0, _turns = 0, _lastTurn = 0;
  Act? _act, _before;

  @override
  void initState() {
    super.initState();
    widget.touches?.addListener(_touched);
    if (KevinAvatar.live) _ticker = createTicker(_tick)..start();
  }

  @override
  void didUpdateWidget(KevinStage old) {
    super.didUpdateWidget(old);
    if (old.touches != widget.touches) {
      old.touches?.removeListener(_touched);
      widget.touches?.addListener(_touched);
    }
  }

  @override
  void dispose() {
    widget.touches?.removeListener(_touched);
    _ticker?.dispose();
    super.dispose();
  }

  void _touched() {
    _quiet = 0;
    if (_act != null) setState(_end);
  }

  void _end() {
    // A full turn stays done: he does not turn back.
    _turns += (_lastTurn / (2 * math.pi)).round() * 2 * math.pi;
    _before = _act;
    _act = null;
    _lastTurn = 0;
  }

  void _tick(Duration now) {
    final dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    // A long gap: the app was away, or another screen was on top. That is
    // not "left open", so the wait starts again.
    if (dt > 1.5) {
      _touched();
      return;
    }
    setState(() {
      _clock += dt;
      if (_act == null) {
        _quiet += dt;
        if (_quiet >= KevinStage.wait) {
          final k = KevinColors.of(context);
          final sky = Sky.at(KevinStage.now(), k, darkTheme: false);
          _act = pickAct(
            KevinStage.random,
            holidayOn(KevinStage.now()),
            sky.kind,
            _before,
            widget.weather?.sky,
          );
          _actT = 0;
        }
      } else {
        _actT += dt;
        if (_actT >= _act!.seconds) {
          _end();
          _quiet = KevinStage.wait - KevinStage.pause;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    final darkTheme = Theme.of(context).brightness == Brightness.dark;
    final weather = widget.weather?.sky;
    final sky = Sky.at(
      widget.at ?? KevinStage.now(),
      k,
      darkTheme: darkTheme,
      weather: weather,
    );
    final frozen = widget.frozen;
    final act = frozen?.$1 ?? _act;
    final u = frozen?.$2 ?? (act == null ? 0.0 : _actT / act.seconds);
    final t = act == null ? 0.0 : u * act.seconds;
    final show = act == null ? Show(move: widget.move) : showFor(act, u, t);
    if (act != null) _lastTurn = show.turn;

    // In the rain he has an umbrella, if his arms are free for it.
    final umbrella =
        (widget.weather?.wet ?? false) &&
        show.hold == KevinHold.none &&
        show.move != KevinMove.juggle &&
        show.hat != KevinHat.sheet &&
        !show.gone;

    return SizedBox(
      height: KevinStage.height,
      child: LayoutBuilder(
        builder: (context, box) {
          final size = Size(box.maxWidth, KevinStage.height);
          final x = size.width / 2 + show.dx * size.width;
          // He goes down a little when he walks down the side of the hill.
          final drop = 0.5 * (hillY(x, size) - hillY(size.width / 2, size));
          ScenePainter scene(Layer layer) => ScenePainter(
            layer,
            sky,
            _clock,
            k.peach,
            act: act,
            u: u,
            t: t,
            darkTheme: darkTheme,
            weather: weather,
            dry: umbrella ? x : null,
            kevinX: x,
          );
          return ClipRect(
            child: Stack(
              children: [
                Positioned.fill(child: CustomPaint(painter: scene(Layer.sky))),
                Positioned.fill(
                  child: CustomPaint(painter: scene(Layer.ground)),
                ),
                if (!show.gone)
                  Positioned(
                    left: x - 95,
                    bottom: 14 - drop,
                    child: KevinAvatar(
                      size: 190,
                      move: show.move,
                      turn: _turns + show.turn,
                      hat: show.hat,
                      hold: umbrella ? KevinHold.umbrella : show.hold,
                    ),
                  ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(painter: scene(Layer.front)),
                  ),
                ),
                Positioned(
                  // On a tablet his words stay in a bubble above him.
                  left: Narrow.side(size.width, max: 420, least: 28),
                  right: Narrow.side(size.width, max: 420, least: 28),
                  top: 6,
                  child: Column(
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: k.card,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: k.edge,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Text(
                          show.say ?? widget.hello,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: k.ink,
                            fontSize: 19,
                            height: 1.25,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      CustomPaint(
                        size: const Size(22, 12),
                        painter: _Tail(k.card),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The small point under the speech bubble.
class _Tail extends CustomPainter {
  _Tail(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close(),
    Paint()..color = color,
  );
  @override
  bool shouldRepaint(_Tail old) => old.color != color;
}
