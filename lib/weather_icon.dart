// The small weather pictures of the weather card: sun, moon, clouds, rain,
// snow. Drawn by code, like Kevin himself: no picture files.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'weather_card.dart';

/// What a picture shows, in words, for a screen reader.
String skyWords(CardSky sky, {required bool isDay}) => switch (sky) {
  CardSky.clear => isDay ? 'sunny' : 'clear',
  CardSky.partly => 'partly cloudy',
  CardSky.cloudy => 'cloudy',
  CardSky.rain => 'rain',
  CardSky.snow => 'snow',
  CardSky.storm => 'thunderstorms',
  CardSky.fog => 'fog',
  CardSky.wind => 'windy',
};

class WeatherIcon extends StatelessWidget {
  const WeatherIcon(this.sky, {super.key, this.isDay = true, this.size = 34});
  final CardSky sky;
  final bool isDay;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _SkyPainter(sky, isDay: isDay),
  );
}

class _SkyPainter extends CustomPainter {
  const _SkyPainter(this.sky, {required this.isDay});
  final CardSky sky;
  final bool isDay;

  static const _rainBlue = Color(0xFF4A90F5);
  static const _snowBlue = Color(0xFF8CC4FF);
  static const _boltYellow = Color(0xFFFFB300);
  static const _lineGray = Color(0xFF9AA3AD);

  /// Every picture is drawn on a square of 100 by 100.
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    switch (sky) {
      case CardSky.clear:
        _sunOrMoon(canvas, const Offset(50, 50), 42);
      case CardSky.partly:
        _sunOrMoon(canvas, const Offset(40, 38), 30);
        _cloud(canvas, const Offset(10, 24));
      case CardSky.cloudy:
        _cloud(canvas, const Offset(2, 6), gray: true);
      case CardSky.rain:
        _cloud(canvas, const Offset(2, -12), gray: true);
        _rain(canvas);
      case CardSky.snow:
        _cloud(canvas, const Offset(2, -12));
        _snow(canvas);
      case CardSky.storm:
        _cloud(canvas, const Offset(2, -12), gray: true);
        _bolt(canvas);
      case CardSky.fog:
        _cloud(canvas, const Offset(2, -16), gray: true);
        _fogLines(canvas);
      case CardSky.wind:
        _windLines(canvas);
    }
    canvas.restore();
  }

  void _sunOrMoon(Canvas canvas, Offset center, double radius) {
    if (isDay) {
      _sun(canvas, center, radius);
    } else {
      _moon(canvas, center, radius);
    }
  }

  /// A sun with a soft wavy edge of eight waves.
  void _sun(Canvas canvas, Offset center, double radius) {
    final edge = Path();
    const steps = 96;
    for (var step = 0; step <= steps; step++) {
      final angle = step / steps * 2 * math.pi;
      final reach = radius * (0.94 + 0.06 * math.cos(8 * angle));
      final point = center + Offset(math.cos(angle), math.sin(angle)) * reach;
      if (step == 0) {
        edge.moveTo(point.dx, point.dy);
      } else {
        edge.lineTo(point.dx, point.dy);
      }
    }
    final box = Rect.fromCircle(center: center, radius: radius);
    const colors = [Color(0xFFFFD42E), Color(0xFFF2A93B)];
    canvas.drawPath(edge, _shaded(box, colors));
  }

  /// A crescent: a disc with a second disc cut out of it.
  void _moon(Canvas canvas, Offset center, double radius) {
    final box = Rect.fromCircle(center: center, radius: radius);
    final disc = Path()..addOval(box);
    final cut = Path()
      ..addOval(
        Rect.fromCircle(
          center: center + Offset(radius * 0.5, -radius * 0.35),
          radius: radius * 0.85,
        ),
      );
    const colors = [Color(0xFFA9CBFF), Color(0xFF5B8DEF)];
    canvas.drawPath(
      Path.combine(PathOperation.difference, disc, cut),
      _shaded(box, colors),
    );
  }

  /// A cloud about 84 wide and 56 high, with its top left corner near [at].
  void _cloud(Canvas canvas, Offset at, {bool gray = false}) {
    final base = RRect.fromRectAndRadius(
      Rect.fromLTWH(at.dx + 6, at.dy + 42, 84, 34),
      const Radius.circular(17),
    );
    var shape = Path()..addRRect(base);
    for (final (center, radius) in const [
      (Offset(34, 46), 18.0),
      (Offset(60, 40), 25.0),
    ]) {
      final puff = Path()
        ..addOval(Rect.fromCircle(center: at + center, radius: radius));
      shape = Path.combine(PathOperation.union, shape, puff);
    }
    final colors = gray
        ? const [Color(0xFFCDD2D8), Color(0xFF979EA8)]
        : const [Color(0xFFF4F6F8), Color(0xFFC3CAD3)];
    canvas.drawPath(shape, _shaded(shape.getBounds(), colors));
  }

  void _rain(Canvas canvas) {
    for (final x in const [30.0, 50.0, 70.0]) {
      canvas.drawLine(Offset(x, 74), Offset(x - 7, 93), _stroke(_rainBlue, 7));
    }
  }

  void _snow(Canvas canvas) {
    final flake = Paint()..color = _snowBlue;
    for (final spot in const [
      Offset(28, 77),
      Offset(50, 77),
      Offset(72, 77),
      Offset(39, 92),
      Offset(61, 92),
    ]) {
      canvas.drawCircle(spot, 5.5, flake);
    }
  }

  void _bolt(Canvas canvas) {
    final bolt = Path()
      ..moveTo(54, 58)
      ..lineTo(36, 80)
      ..lineTo(48, 80)
      ..lineTo(42, 98)
      ..lineTo(64, 73)
      ..lineTo(52, 73)
      ..close();
    canvas.drawPath(bolt, Paint()..color = _boltYellow);
  }

  void _fogLines(Canvas canvas) {
    canvas.drawLine(
      const Offset(16, 74),
      const Offset(84, 74),
      _stroke(_lineGray, 6),
    );
    canvas.drawLine(
      const Offset(28, 88),
      const Offset(72, 88),
      _stroke(_lineGray, 6),
    );
  }

  void _windLines(Canvas canvas) {
    final paint = _stroke(_lineGray, 7);
    final upper = Path()
      ..moveTo(12, 42)
      ..lineTo(62, 42)
      ..arcToPoint(
        const Offset(50, 24),
        radius: const Radius.circular(12),
        clockwise: false,
      );
    final lower = Path()
      ..moveTo(12, 60)
      ..lineTo(76, 60)
      ..arcToPoint(const Offset(64, 80), radius: const Radius.circular(12));
    canvas.drawPath(upper, paint);
    canvas.drawPath(lower, paint);
  }

  Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round;

  Paint _shaded(Rect box, List<Color> colors) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: colors,
    ).createShader(box);

  @override
  bool shouldRepaint(_SkyPainter old) => old.sky != sky || old.isDay != isDay;
}
