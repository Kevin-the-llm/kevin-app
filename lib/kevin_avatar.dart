// Kevin, drawn. A small octopus made of code: no picture file, no package.
//
// He is flat, but he can turn. `turn` is an angle around his own up-axis:
// each arm sits at (k + 0.5) * 45 degrees + turn, so that no arm hangs down
// his middle when he looks at you. Its side position comes from the
// sine and its draw order from the cosine. The face slides sideways by the
// same angle, gets narrow near the edge, and is hidden at the back.
//
// How he is painted, in this order, so that he reads as one soft body:
//   1. the outline of the head and the body, as two dark shapes underneath;
//   2. the arms from back to front, each with its own outline, so one arm
//      has a line against the next arm;
//   3. the colour of the body and the head on top, with no line of their
//      own. That covers the place where each arm starts, so an arm has no
//      line against the body;
//   4. the face;
//   5. an arm that lies on top of the head (the "think" arm), then a patch
//      of body colour over the place where it starts.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

enum KevinMove {
  idle,
  wave,
  walk,
  think,
  cheer,
  drum,
  hop,
  dance,
  stretch,
  nap,
  juggle,
  listen,
  talk,
}

/// What he has on his head. A sheet covers all of him: he plays a ghost.
enum KevinHat { none, party, green, witch, santa, sheet }

/// What he has in an arm. Coins change the balls of a juggle to gold.
enum KevinHold {
  none,
  pie,
  sparkler,
  flag,
  heart,
  leaf,
  clover,
  umbrella,
  bigHeart,
  coins;

  /// These go in the arm that he holds up.
  bool get raises => index >= pie.index && index <= umbrella.index;
}

/// A heart with its middle at [c], about [s] wide.
Path heartPath(Offset c, double s) {
  final w = s / 2;
  return Path()
    ..moveTo(c.dx, c.dy + w * 0.9)
    ..cubicTo(
      c.dx - w * 1.9,
      c.dy - w * 0.3,
      c.dx - w * 0.9,
      c.dy - w * 1.5,
      c.dx,
      c.dy - w * 0.5,
    )
    ..cubicTo(
      c.dx + w * 0.9,
      c.dy - w * 1.5,
      c.dx + w * 1.9,
      c.dy - w * 0.3,
      c.dx,
      c.dy + w * 0.9,
    )
    ..close();
}

/// A leaf with its middle at [c], [s] long.
Path leafPath(Offset c, double s) => Path()
  ..moveTo(c.dx, c.dy - s / 2)
  ..quadraticBezierTo(c.dx + s / 2, c.dy, c.dx, c.dy + s / 2)
  ..quadraticBezierTo(c.dx - s / 2, c.dy, c.dx, c.dy - s / 2)
  ..close();

class KevinAvatar extends StatefulWidget {
  const KevinAvatar({
    super.key,
    this.size = 96,
    this.move = KevinMove.idle,
    this.turn = 0,
    this.still = false,
    this.shadow = true,
    this.head = false,
    this.hat = KevinHat.none,
    this.hold = KevinHold.none,
  });

  final double size;

  /// What he does. Wave and cheer play one time and go back to idle.
  final KevinMove move;

  /// Radians. 0 = he looks at you, pi = you see his back.
  final double turn;

  /// A picture that does not move (for small copies in a list).
  final bool still;
  final bool shadow;

  /// Only his head, for a small picture next to an answer.
  final bool head;
  final KevinHat hat;
  final KevinHold hold;

  /// Tests set this to false: a ticker that never stops would keep
  /// `pumpAndSettle` waiting for ever.
  static bool live = true;

  @override
  State<KevinAvatar> createState() => _KevinState();
}

class _KevinState extends State<KevinAvatar>
    with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  Duration _last = Duration.zero;
  final _pose = KevinPose();
  late KevinMove _playing = widget.move;
  double _started = 0;

  bool get _moves => KevinAvatar.live && !widget.still;

  @override
  void initState() {
    super.initState();
    if (_moves) {
      _ticker = createTicker(_tick)..start();
    } else {
      _pose.settle(widget.move, widget.turn, raise: widget.hold.raises);
    }
  }

  @override
  void didUpdateWidget(KevinAvatar old) {
    super.didUpdateWidget(old);
    if (old.move != widget.move) {
      _playing = widget.move;
      _started = _pose.t;
    }
    if (!_moves) {
      _pose.settle(widget.move, widget.turn, raise: widget.hold.raises);
    }
  }

  void _tick(Duration now) {
    final dt = math.min(0.05, (now - _last).inMicroseconds / 1e6);
    _last = now;
    final since = _pose.t - _started;
    if (_playing == KevinMove.wave && since > 2.2 ||
        _playing == KevinMove.cheer && since > 1.3) {
      _playing = KevinMove.idle;
    }
    setState(
      () => _pose.step(
        dt,
        _playing,
        widget.turn,
        since,
        raise: widget.hold.raises,
      ),
    );
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.size,
    height: widget.size,
    child: CustomPaint(
      painter: _KevinPainter(
        _pose.copy(),
        widget.shadow,
        widget.head,
        widget.hat,
        widget.hold,
      ),
      size: Size.square(widget.size),
    ),
  );
}

/// Everything the painter needs to know about one moment.
class KevinPose {
  double t = 0, yaw = 0, jump = 0;
  double wave = 0, think = 0, cheer = 0, walk = 0, drum = 0;
  double hop = 0, dance = 0, stretch = 0;
  double nap = 0, juggle = 0, hold = 0;
  double listen = 0, talk = 0;

  /// Where his eyes look: -1 = to his right, 1 = to his left.
  double look = 0;

  KevinPose copy() => KevinPose()
    ..t = t
    ..yaw = yaw
    ..jump = jump
    ..wave = wave
    ..think = think
    ..cheer = cheer
    ..walk = walk
    ..drum = drum
    ..hop = hop
    ..dance = dance
    ..stretch = stretch
    ..nap = nap
    ..juggle = juggle
    ..hold = hold
    ..listen = listen
    ..talk = talk
    ..look = look;

  static double _ease(double a, double b, double k) => a + (b - a) * k;

  /// The angle of arm [k] (0 to 7) around him. The half step puts the arms
  /// in pairs, left and right of his middle: with a turn of 0 no arm is in
  /// front of his body or behind it.
  static double armAngle(int k, double yaw) => (k + 0.5) * math.pi / 4 + yaw;

  /// The arm on the other side of his middle from arm [k]: 0 and 7, 1 and 6,
  /// 2 and 5, 3 and 4.
  static int mirror(int k) => 7 - k;

  /// Where a raised side arm aims. Only arm 1 (his left) and arm 6 (his
  /// right) are raised. They sit 22.5 degrees in front of his side, but a
  /// raised arm (wave, cheer, listen, think, juggle) aims straight out from
  /// his side: 90 degrees + turn for an arm on the left (k < 4), 270 degrees
  /// + turn on the right. So it reaches as far to the left as to the right.
  static double raisedAngle(int k, double yaw) =>
      (k < 4 ? math.pi / 2 : 3 * math.pi / 2) + yaw;

  /// The pose at rest in [move]: for a picture that does not move.
  void settle(KevinMove move, double turn, {bool raise = false}) {
    // A still picture of a move shows it at a moment where it is clear.
    t = switch (move) {
      KevinMove.drum => 0.14,
      KevinMove.hop => 0.26,
      KevinMove.dance => 0.31,
      KevinMove.juggle => 0.2,
      KevinMove.nap => 0.9,
      KevinMove.talk => 0.2,
      _ => 0,
    };
    yaw = turn;
    jump = 0;
    wave = move == KevinMove.wave ? 1 : 0;
    think = move == KevinMove.think ? 1 : 0;
    cheer = move == KevinMove.cheer ? 1 : 0;
    drum = move == KevinMove.drum ? 1 : 0;
    hop = move == KevinMove.hop ? 1 : 0;
    dance = move == KevinMove.dance ? 1 : 0;
    stretch = move == KevinMove.stretch ? 1 : 0;
    nap = move == KevinMove.nap ? 1 : 0;
    juggle = move == KevinMove.juggle ? 1 : 0;
    hold = raise ? 1 : 0;
    listen = move == KevinMove.listen ? 1 : 0;
    talk = move == KevinMove.talk ? 1 : 0;
    jump = 7 * nap;
    if (hop > 0) jump = -30 * math.sin(t * 6).abs();
    look = move == KevinMove.think ? 0.8 : 0;
    walk = 0;
  }

  void step(
    double dt,
    KevinMove move,
    double turn,
    double since, {
    bool raise = false,
  }) {
    t += dt;
    final k = math.min(1.0, dt * 7);
    wave = _ease(wave, move == KevinMove.wave ? 1 : 0, k);
    think = _ease(think, move == KevinMove.think ? 1 : 0, k);
    cheer = _ease(cheer, move == KevinMove.cheer ? 1 : 0, k);
    walk = _ease(walk, move == KevinMove.walk ? 1 : 0, k);
    drum = _ease(drum, move == KevinMove.drum ? 1 : 0, k);
    hop = _ease(hop, move == KevinMove.hop ? 1 : 0, k);
    dance = _ease(dance, move == KevinMove.dance ? 1 : 0, k);
    juggle = _ease(juggle, move == KevinMove.juggle ? 1 : 0, k);
    listen = _ease(listen, move == KevinMove.listen ? 1 : 0, k);
    talk = _ease(talk, move == KevinMove.talk ? 1 : 0, k);
    hold = _ease(hold, raise ? 1 : 0, k);
    // He goes to sleep slowly and wakes up fast.
    nap = _ease(
      nap,
      move == KevinMove.nap ? 1 : 0,
      move == KevinMove.nap ? k * 0.3 : k,
    );
    // A stretch is slow: the arms go up like a yawn.
    stretch = _ease(stretch, move == KevinMove.stretch ? 1 : 0, k * 0.35);
    // While he thinks, his eyes go slowly from side to side.
    look = _ease(
      look,
      move == KevinMove.think
          ? math.sin(t * 1.3)
          : move == KevinMove.listen
          ? 0.5
          : 0,
      k,
    );
    yaw = _ease(yaw, turn, math.min(1.0, dt * 5));
    jump =
        -3 * math.sin(t * 2.2) -
        walk * 5 * math.sin(t * 10).abs() -
        hop * 30 * math.sin(t * 6).abs() +
        nap * 7;
    if (move == KevinMove.cheer && since < 1.0) {
      jump -= 46 * math.sin(math.pi * math.min(1.0, since / 0.9));
    }
  }
}

class _Arm {
  _Arm(this.depth, this.onTop, this.path, this.patch);
  final double depth;
  final bool onTop;
  final Path path;
  final Offset patch;
}

class _KevinPainter extends CustomPainter {
  _KevinPainter(this.p, this.shadow, this.head, this.hat, this.hold);
  final KevinPose p;
  final bool shadow, head;
  final KevinHat hat;
  final KevinHold hold;

  /// Where the arm that he holds up ends. A thing in his arm is drawn there.
  Offset _tip = Offset.zero;

  static const coral = Color(0xFFFA9F7C);
  static const line = Color(0xFFB5573A);
  static const cheek = Color(0xFFF4847A);
  static const eye = Color(0xFF2A1A16);

  static double _ease(double a, double b, double k) => a + (b - a) * k;

  _Arm _arm(int k) {
    final f = KevinPose.armAngle(k, p.yaw), s = math.sin(f), c = math.cos(f);
    final rx = 150 + 46 * s, ry = 176 + 5 * c + p.jump;
    var tx = 150 + 108 * s;
    var ty = 238 + 14 * c - 10 * s.abs() + 4 * math.sin(p.t * 2 + k) + p.jump;
    var cx = 150 + 72 * s, cy = 236 + 10 * c + p.jump;
    // Walk: an arm and its mirror arm step together, and each pair steps
    // opposite to the pair next to it.
    final pair = k < 4 ? k : KevinPose.mirror(k);
    final swing = math.sin(p.t * 10 + pair * math.pi);
    ty -= 12 * math.max(0, swing) * p.walk;
    tx += 8 * swing * p.walk;
    // Drum: the two front arms tap the ground, one after the other.
    if ((k == 0 || k == 7) && p.drum > 0) {
      final beat = math.sin(p.t * 11 + (k == 0 ? 0 : math.pi));
      ty -= 20 * math.max(0, beat) * p.drum;
    }
    // Hop: the arms are left behind a little when he goes up.
    ty += 0.45 * (p.jump + 3 * math.sin(p.t * 2.2)) * p.hop * -1;
    // Dance: a wave runs through all eight arms.
    if (p.dance > 0) {
      ty -= 12 * math.sin(p.t * 6 + k * 0.8) * p.dance;
      tx += 7 * math.cos(p.t * 6 + k * 0.8) * p.dance;
    }
    final raised = KevinPose.raisedAngle(k, p.yaw);
    final r = math.sin(raised);
    var up = 0.0;
    if (k == 1) {
      up = [p.wave, p.cheer, p.stretch, p.hold].reduce(math.max);
    }
    if (k == 6) up = math.max(p.cheer, p.stretch);
    if (up > 0) {
      tx = _ease(
        tx,
        150 +
            120 * r +
            12 * math.sin(p.t * 9) * p.wave +
            10 * math.sin(p.t * 2.2) * p.stretch,
        up,
      );
      ty = _ease(ty, 92 + p.jump, up);
      cx = _ease(cx, 150 + 128 * r, up);
      cy = _ease(cy, 200 + p.jump, up);
    }
    // Listen: one arm goes up next to his head, like a hand behind an ear.
    if (k == 1 && p.listen > 0) {
      tx = _ease(tx, 150 + 96 * r, p.listen);
      ty = _ease(ty, 108 + 3 * math.sin(p.t * 2.5) + p.jump, p.listen);
      cx = _ease(cx, 150 + 138 * r, p.listen);
      cy = _ease(cy, 176 + p.jump, p.listen);
    }
    if (k == 6 && p.think > 0) {
      tx = _ease(tx, 150 + 62 * r, p.think);
      ty = _ease(ty, 58 + 3 * math.sin(p.t * 3) + p.jump, p.think);
      cx = _ease(cx, 150 + 132 * r, p.think);
      cy = _ease(cy, 150 + p.jump, p.think);
    }
    // Juggle: the two side arms throw, one after the other.
    if ((k == 1 || k == 6) && p.juggle > 0) {
      final toss = math.max(0, math.sin(p.t * 7 + (k == 1 ? 0 : math.pi)));
      tx = _ease(tx, 150 + 112 * r, p.juggle);
      ty = _ease(ty, 170 - 24 * toss + p.jump, p.juggle);
      cx = _ease(cx, 150 + 126 * r, p.juggle);
      cy = _ease(cy, 216 + p.jump, p.juggle);
    }
    if (k == 1) _tip = Offset(tx, ty);
    final path = Path()
      ..moveTo(rx, ry)
      ..quadraticBezierTo(cx, cy, tx, ty);
    final patch = Offset(
      rx + (150 - rx) * 0.16,
      ry + (186 + p.jump - ry) * 0.16,
    );
    // The two side arms are put in front of or behind the others by the
    // angle they aim at, so a raised arm behind his side is drawn behind.
    final depth = (k == 1 || k == 6) ? math.cos(raised) : c;
    return _Arm(
      depth,
      k == 6 && p.think > 0.5 && math.cos(raised) > -0.3,
      path,
      patch,
    );
  }

  void _part(
    Canvas canvas,
    double angle,
    double y,
    double rx,
    double ry,
    Color color,
  ) {
    final f = p.yaw + angle, c = math.cos(f);
    if (c <= 0.05) return;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(150 + 74 * math.sin(f), y + p.jump),
        width: 2 * rx * c,
        height: 2 * ry,
      ),
      Paint()..color = color,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (head) {
      canvas.clipRect(Offset.zero & size);
      canvas.scale(size.width / 176);
      canvas.translate(-62, -34);
    } else {
      canvas.scale(size.width / 300);
    }
    final fill = Paint()..color = coral;
    final dark = Paint()..color = line;
    final armLine = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 38
      ..strokeCap = StrokeCap.round;
    final armFill = Paint()
      ..color = coral
      ..style = PaintingStyle.stroke
      ..strokeWidth = 29
      ..strokeCap = StrokeCap.round;

    if (shadow && !head) {
      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(150, 272),
          width: 2 * (92 + p.jump * 0.5),
          height: 22,
        ),
        Paint()..color = line.withValues(alpha: 0.16),
      );
    }
    final tilt =
        7 * p.think +
        6 * p.listen +
        2 * p.talk * math.sin(p.t * 3) +
        3 * p.walk * math.sin(p.t * 10) -
        4 * p.wave +
        2.5 * p.drum * math.sin(p.t * 11) +
        8 * p.dance * math.sin(p.t * 6) +
        3 * p.stretch * math.sin(p.t * 2.2);
    canvas.save();
    canvas.translate(150, 210);
    canvas.rotate(tilt * math.pi / 180);
    canvas.translate(-150, -210);

    final headAt = Offset(150, 120 + p.jump), body = Offset(150, 186 + p.jump);
    final arms = [for (var k = 0; k < 8; k++) _arm(k)]
      ..sort((a, b) => a.depth.compareTo(b.depth));

    canvas.drawCircle(headAt, 80.5, dark);
    canvas.drawOval(
      Rect.fromCenter(center: body, width: 153, height: 75),
      dark,
    );
    for (final a in arms.where((a) => !a.onTop)) {
      canvas.drawPath(a.path, armLine);
      canvas.drawPath(a.path, armFill);
    }
    canvas.drawOval(
      Rect.fromCenter(center: body, width: 144, height: 66),
      fill,
    );
    canvas.drawCircle(headAt, 76, fill);

    // In a stretch his eyes are closed, like in a yawn.
    final blink =
        (p.t % 3.6) < 0.12 && p.t > 0 || p.stretch > 0.6 || p.nap > 0.5;
    final eyeY = 128 - 5 * p.think;
    _part(canvas, -0.62, 150, 15, 9, cheek);
    _part(canvas, 0.62, 150, 15, 9, cheek);
    final glance = 0.12 * p.look;
    _part(canvas, -0.36 + glance, eyeY, 10, blink ? 1 : 11, eye);
    _part(canvas, 0.36 + glance, eyeY, 10, blink ? 1 : 11, eye);
    if (!blink) {
      _part(canvas, -0.40 + glance, eyeY - 4, 3, 3, Colors.white);
      _part(canvas, 0.32 + glance, eyeY - 4, 3, 3, Colors.white);
    }
    final face = math.cos(p.yaw);
    if (face > 0.05) {
      final mx = 150 + 74 * math.sin(p.yaw), my = 150 + p.jump, w = 11 * face;
      canvas.drawPath(
        Path()
          ..moveTo(mx - w, my)
          ..quadraticBezierTo(
            mx,
            my + 11 + 4 * p.cheer + 4 * p.stretch,
            mx + w,
            my,
          ),
        Paint()
          ..color = line.withValues(alpha: 1 - 0.8 * p.talk)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round,
      );
      // Talk: his mouth opens and closes, not always the same amount.
      if (p.talk > 0.05) {
        final open =
            (3 +
                13 *
                    math.sin(p.t * 9).abs() *
                    (0.6 + 0.4 * math.sin(p.t * 4.3))) *
            p.talk;
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(mx, my + 6),
            width: 1.7 * w,
            height: open,
          ),
          Paint()..color = eye,
        );
      }
    }
    for (final a in arms.where((a) => a.onTop)) {
      canvas.drawPath(a.path, armLine);
      canvas.drawPath(a.path, armFill);
      canvas.drawCircle(a.patch, 20, fill);
    }
    if (!head) {
      if (hold == KevinHold.bigHeart) {
        final heart = heartPath(
          Offset(150, 204 + p.jump),
          84 * (1 + 0.06 * math.sin(p.t * 5)),
        );
        canvas.drawPath(heart, Paint()..color = const Color(0xFFE5484D));
        canvas.drawPath(heart, _edge(const Color(0xFFA32A2E)));
      }
      if (p.hold > 0.6) _held(canvas);
      if (p.juggle > 0.3) _balls(canvas);
      if (hat == KevinHat.sheet) _sheet(canvas);
    }
    if (hat != KevinHat.sheet) _hat(canvas, p.jump);
    canvas.restore();
    if (p.nap > 0.5 && !head) _zzz(canvas);

    // Three thought dots next to his head. They light up one by one.
    if (p.think > 0.3 && !head) {
      const dots = [
        (Offset(236, 70), 5.0),
        (Offset(252, 50), 7.0),
        (Offset(272, 26), 10.0),
      ];
      for (var i = 0; i < dots.length; i++) {
        final lit = ((p.t * 1.6).floor() % 4) > i || p.t == 0;
        canvas.drawCircle(
          dots[i].$1.translate(0, p.jump),
          dots[i].$2,
          Paint()
            ..color = line.withValues(alpha: (lit ? 0.55 : 0.16) * p.think),
        );
      }
    }
  }

  static Paint _f(Color c) => Paint()..color = c;
  static Paint _edge(Color c, [double w = 4]) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// A number from 0 to 1 that looks random and is the same each time.
  static double _noise(int a, int b) {
    final v = math.sin(a * 127.1 + b * 311.7) * 43758.5453;
    return v - v.floorToDouble();
  }

  void _hat(Canvas canvas, double j) {
    switch (hat) {
      case KevinHat.none || KevinHat.sheet:
        return;
      case KevinHat.party:
        canvas.save();
        canvas.translate(150, 52 + j);
        canvas.rotate(-0.2);
        final cone = Path()
          ..moveTo(-34, 0)
          ..lineTo(34, 0)
          ..lineTo(0, -74)
          ..close();
        canvas.drawPath(cone, _f(const Color(0xFF3BA99C)));
        canvas.save();
        canvas.clipPath(cone);
        for (var y = -60.0; y < 0; y += 24) {
          canvas.drawRect(
            Rect.fromLTWH(-40, y, 80, 10),
            _f(const Color(0xFFF2B544)),
          );
        }
        canvas.restore();
        canvas.drawPath(cone, _edge(const Color(0xFF237066)));
        canvas.drawCircle(const Offset(0, -76), 9, _f(const Color(0xFFF0603F)));
        canvas.restore();
      case KevinHat.green:
        const green = Color(0xFF2E9E5B), deep = Color(0xFF1F6E3F);
        final crown = RRect.fromRectAndRadius(
          Rect.fromLTWH(112, -10 + j, 76, 64),
          const Radius.circular(8),
        );
        canvas.drawRRect(crown, _f(green));
        canvas.drawRRect(crown, _edge(deep));
        canvas.drawRect(Rect.fromLTWH(114, 32 + j, 72, 14), _f(deep));
        canvas.drawRect(
          Rect.fromLTWH(141, 31 + j, 18, 16),
          _edge(const Color(0xFFE8B923), 4),
        );
        final brim = Rect.fromCenter(
          center: Offset(150, 54 + j),
          width: 128,
          height: 20,
        );
        canvas.drawOval(brim, _f(green));
        canvas.drawOval(brim, _edge(deep));
      case KevinHat.witch:
        const dark = Color(0xFF3B2A55), deep = Color(0xFF241836);
        final cone = Path()
          ..moveTo(104, 54 + j)
          ..quadraticBezierTo(140, 10 + j, 178, -44 + j)
          ..quadraticBezierTo(176, 16 + j, 196, 54 + j)
          ..close();
        canvas.drawPath(cone, _f(dark));
        canvas.save();
        canvas.clipPath(cone);
        canvas.drawRect(
          Rect.fromLTWH(100, 34 + j, 100, 11),
          _f(const Color(0xFFF08A24)),
        );
        canvas.restore();
        canvas.drawPath(cone, _edge(deep));
        final brim = Rect.fromCenter(
          center: Offset(150, 56 + j),
          width: 156,
          height: 22,
        );
        canvas.drawOval(brim, _f(dark));
        canvas.drawOval(brim, _edge(deep));
      case KevinHat.santa:
        const red = Color(0xFFD7263D), deep = Color(0xFF8E1525);
        const fur = Color(0xFFFFFBF5), furEdge = Color(0xFFCFC3B6);
        final cap = Path()
          ..moveTo(92, 62 + j)
          ..cubicTo(98, -14 + j, 176, -28 + j, 232, 44 + j)
          ..quadraticBezierTo(196, 22 + j, 208, 62 + j)
          ..close();
        canvas.drawPath(cap, _f(red));
        canvas.drawPath(cap, _edge(deep));
        final band = RRect.fromRectAndRadius(
          Rect.fromLTWH(84, 52 + j, 132, 22),
          const Radius.circular(11),
        );
        canvas.drawRRect(band, _f(fur));
        canvas.drawRRect(band, _edge(furEdge, 3));
        canvas.drawCircle(Offset(232, 46 + j), 13, _f(fur));
        canvas.drawCircle(Offset(232, 46 + j), 13, _edge(furEdge, 3));
    }
  }

  /// A white sheet with two holes: Kevin is a ghost.
  void _sheet(Canvas canvas) {
    final j = p.jump, sway = 4 * math.sin(p.t * 3);
    final sheet = Path()
      ..moveTo(62, 124 + j)
      ..arcToPoint(Offset(238, 124 + j), radius: const Radius.circular(88))
      ..lineTo(246 + sway, 262)
      ..quadraticBezierTo(224, 244, 202 + sway, 264)
      ..quadraticBezierTo(176, 244, 150 + sway, 264)
      ..quadraticBezierTo(124, 244, 98 + sway, 264)
      ..quadraticBezierTo(76, 244, 54 + sway, 262)
      ..close();
    canvas.drawPath(sheet, _f(const Color(0xFFFDFBF7)));
    canvas.drawPath(sheet, _edge(const Color(0xFFB9B0A6)));
    for (final x in const [124.0, 176.0]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, 124 + j), width: 20, height: 28),
        _f(eye),
      );
    }
    canvas.drawOval(
      Rect.fromCenter(center: Offset(150, 162 + j), width: 14, height: 18),
      _f(eye),
    );
  }

  void _held(Canvas canvas) {
    final at = _tip;
    switch (hold) {
      case KevinHold.pie:
        final c = at.translate(0, -16);
        for (final dx in const [-11.0, 11.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(c.dx + dx, c.dy - 26)
              ..quadraticBezierTo(
                c.dx + dx + 9 * math.sin(p.t * 3 + dx),
                c.dy - 38,
                c.dx + dx,
                c.dy - 50,
              ),
            _edge(line.withValues(alpha: 0.35), 3),
          );
        }
        final dome = Rect.fromCenter(center: c, width: 64, height: 44);
        canvas.drawArc(
          dome,
          math.pi,
          math.pi,
          true,
          _f(const Color(0xFFC9692C)),
        );
        canvas.drawArc(
          dome,
          math.pi,
          math.pi,
          false,
          _edge(const Color(0xFF8A4318), 3),
        );
        final crust = RRect.fromRectAndRadius(
          Rect.fromCenter(center: c.translate(0, 3), width: 76, height: 13),
          const Radius.circular(6),
        );
        canvas.drawRRect(crust, _f(const Color(0xFFE8C08A)));
        canvas.drawRRect(crust, _edge(const Color(0xFF8A4318), 3));
      case KevinHold.sparkler:
        final end = at.translate(8, -58);
        canvas.drawLine(at, end, _edge(const Color(0xFF8A8078), 3));
        final frame = (p.t * 14).floor();
        for (var i = 0; i < 12; i++) {
          final a = i * math.pi / 6 + _noise(i, frame);
          final dir = Offset(math.cos(a), math.sin(a));
          canvas.drawLine(
            end + dir * 5,
            end + dir * (9 + 17 * _noise(frame, i)),
            _edge(const Color(0xFFF2B544), 2.5),
          );
        }
        canvas.drawCircle(end, 5, _f(const Color(0xFFFFF3C4)));
      case KevinHold.flag:
        final top = at.translate(0, -86);
        canvas.drawLine(at, top, _edge(line));
        final cloth = Rect.fromLTWH(top.dx + 2, top.dy, 55, 35);
        canvas.drawRect(cloth, _f(Colors.white));
        for (var i = 0; i < 5; i += 2) {
          canvas.drawRect(
            Rect.fromLTWH(cloth.left, cloth.top + i * 7, 55, 7),
            _f(const Color(0xFFD7263D)),
          );
        }
        canvas.drawRect(
          Rect.fromLTWH(cloth.left, cloth.top, 24, 21),
          _f(const Color(0xFF1B4F9C)),
        );
        canvas.drawRect(cloth, _edge(line, 2));
      case KevinHold.heart:
        final heart = heartPath(at.translate(0, -22), 36);
        canvas.drawPath(heart, _f(const Color(0xFFE5484D)));
        canvas.drawPath(heart, _edge(const Color(0xFFA32A2E), 3));
      case KevinHold.leaf:
        final leaf = leafPath(at.translate(0, -24), 40);
        canvas.drawPath(leaf, _f(const Color(0xFFE0862F)));
        canvas.drawPath(leaf, _edge(const Color(0xFF9A5B2E), 3));
      case KevinHold.clover:
        final c = at.translate(0, -34);
        canvas.drawLine(at, c, _edge(const Color(0xFF1F6E3F), 3.5));
        for (final d in const [
          Offset(-8, -8),
          Offset(8, -8),
          Offset(-8, 8),
          Offset(8, 8),
        ]) {
          canvas.drawCircle(c + d, 10, _f(const Color(0xFF2E9E5B)));
        }
      case KevinHold.umbrella:
        const teal = Color(0xFF3BA99C), deep = Color(0xFF237066);
        // The top stays over his head when he turns.
        final top = Offset(150 + (at.dx - 150) * 0.2, 48 + p.jump);
        canvas.drawLine(at, top, _edge(line, 5));
        final canopy = Rect.fromCenter(center: top, width: 212, height: 124);
        canvas.drawArc(canopy, math.pi, math.pi, true, _f(teal));
        for (final dx in const [-54.0, 0.0, 54.0]) {
          canvas.drawLine(
            top.translate(0, -62),
            top.translate(dx, 0),
            _edge(deep, 2.5),
          );
        }
        canvas.drawArc(canopy, math.pi, math.pi, true, _edge(deep));
        canvas.drawCircle(top.translate(0, -64), 5, _f(deep));
      case KevinHold.none || KevinHold.bigHeart || KevinHold.coins:
        break;
    }
  }

  void _balls(Canvas canvas) {
    const colors = [Color(0xFFF0603F), Color(0xFF3BA99C), Color(0xFFF2B544)];
    final gold = hold == KevinHold.coins;
    for (var i = 0; i < 3; i++) {
      final beat = (p.t * 0.8 + i / 3) % 2;
      final back = beat >= 1, q = back ? beat - 1 : beat;
      final at = Offset(
        150 + 105 * math.cos(math.pi * q) * (back ? -1 : 1),
        162 - (back ? 122 : 140) * math.sin(math.pi * q) + p.jump,
      );
      final color = gold ? const Color(0xFFE8B923) : colors[i];
      canvas.drawCircle(at, 11, _f(color.withValues(alpha: p.juggle)));
      if (gold) {
        canvas.drawCircle(
          at,
          11,
          _edge(const Color(0xFFA67C00).withValues(alpha: p.juggle), 3),
        );
      }
    }
  }

  /// Three small "z" next to his head. They go up one after the other.
  void _zzz(Canvas canvas) {
    const spots = [
      (Offset(232, 84), 7.0),
      (Offset(250, 58), 9.0),
      (Offset(272, 28), 12.0),
    ];
    for (var i = 0; i < spots.length; i++) {
      final beat = (p.t * 0.6 - i * 0.25) % 1;
      final alpha = p.t == 0 ? 0.6 : math.sin(math.pi * beat) * 0.7;
      final c = spots[i].$1.translate(0, p.jump - 6 * beat), s = spots[i].$2;
      canvas.drawPath(
        Path()
          ..moveTo(c.dx - s, c.dy - s)
          ..lineTo(c.dx + s, c.dy - s)
          ..lineTo(c.dx - s, c.dy + s)
          ..lineTo(c.dx + s, c.dy + s),
        _edge(line.withValues(alpha: alpha * p.nap), 3.5),
      );
    }
  }

  @override
  bool shouldRepaint(_KevinPainter old) => true;
}

/// Kevin while he works on an answer. He does not hold one pose: he thinks,
/// drums with his arms, walks up and down, stretches, hops, turns around
/// one time and dances. An
/// answer with a video takes a minute, and a still picture looks stuck.
class KevinThinking extends StatefulWidget {
  const KevinThinking({super.key, this.size = 64});
  final double size;

  /// What he does, in order, again and again: (move, turn, seconds, spin).
  static const beats = [
    (KevinMove.think, 0.0, 4, false),
    (KevinMove.drum, 0.0, 3, false),
    (KevinMove.walk, 0.9, 2, false),
    (KevinMove.walk, -0.9, 2, false),
    (KevinMove.stretch, 0.0, 4, false),
    (KevinMove.think, 0.0, 4, false),
    (KevinMove.hop, 0.0, 3, false),
    (KevinMove.idle, 0.0, 2, true), // one full turn
    (KevinMove.dance, 0.0, 4, false),
  ];

  @override
  State<KevinThinking> createState() => _ThinkingState();
}

class _ThinkingState extends State<KevinThinking> {
  Timer? _next;
  int _at = 0;
  double _turns = 0; // full turns done so far, as an angle

  @override
  void initState() {
    super.initState();
    if (KevinAvatar.live) _plan();
  }

  void _plan() {
    _next = Timer(Duration(seconds: KevinThinking.beats[_at].$3), () {
      if (!mounted) return;
      setState(() {
        _at = (_at + 1) % KevinThinking.beats.length;
        if (KevinThinking.beats[_at].$4) _turns += 2 * math.pi;
      });
      _plan();
    });
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final beat = KevinThinking.beats[_at];
    return KevinAvatar(
      size: widget.size,
      move: beat.$1,
      turn: _turns + beat.$2,
      shadow: false,
    );
  }
}

/// What the app says while Kevin works. The words change with time, so a
/// long wait does not look like a stuck app.
class ThinkingWords extends StatefulWidget {
  const ThinkingWords({super.key, this.style});
  final TextStyle? style;

  static String at(int seconds) => seconds < 8
      ? 'Kevin thinks...'
      : seconds < 25
      ? 'Kevin works on it...'
      : seconds < 75
      ? 'Still at work. Some answers take a minute.'
      : 'Almost there...';

  @override
  State<ThinkingWords> createState() => _WordsState();
}

class _WordsState extends State<ThinkingWords> {
  Timer? _tick;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    if (KevinAvatar.live) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _seconds++);
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Text(ThinkingWords.at(_seconds), style: widget.style);
}
