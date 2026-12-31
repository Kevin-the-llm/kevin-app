// The small map on a place card: the place, and the way there. It is a still
// picture. A tap on it opens a maps app.
//
// The app draws it itself from the tiles of Kevin Maps on the home server. A
// whole map library would make the app much bigger for one small picture.
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'map_tile.dart';
import 'map_window.dart';
import 'place_card.dart';

/// Gets the bytes of a tile, or null where the map has none.
typedef TileLoader = Future<Uint8List?> Function(TileAddress tile);

/// The same colors as in Kevin Maps.
class _MapColors {
  const _MapColors({
    required this.land,
    required this.park,
    required this.water,
    required this.road,
    required this.roadEdge,
    required this.mainRoad,
    required this.label,
  });
  final Color land, park, water, road, roadEdge, mainRoad, label;

  static const light = _MapColors(
    land: Color(0xFFF4ECDF),
    park: Color(0xFFD6E5C8),
    water: Color(0xFFB9DAE5),
    road: Colors.white,
    roadEdge: Color(0xFFDFD1BE),
    mainRoad: Color(0xFFFBDDA6),
    label: Color(0xFF5E473B),
  );
  static const dark = _MapColors(
    land: Color(0xFF211915),
    park: Color(0xFF25342A),
    water: Color(0xFF1B3742),
    road: Color(0xFF42352D),
    roadEdge: Color(0xFF15100D),
    mainRoad: Color(0xFF6A5334),
    label: Color(0xFFD9C4B5),
  );
}

const _layers = {'water', 'landuse', 'roads', 'places'};
const _greenKinds = {
  'park',
  'forest',
  'wood',
  'nature_reserve',
  'golf_course',
  'cemetery',
  'grass',
};

class SmallMap extends StatefulWidget {
  const SmallMap({
    super.key,
    required this.place,
    required this.loadTile,
    this.way = const [],
  });
  final MapPoint place;

  /// The route to the place, or empty.
  final List<MapPoint> way;
  final TileLoader loadTile;

  @override
  State<SmallMap> createState() => _SmallMapState();
}

class _SmallMapState extends State<SmallMap> {
  final _tiles = <TileAddress, Map<String, List<MapShape>>>{};
  final _asked = <TileAddress>{};

  /// Loads a tile that nobody asked for yet. When it fails, its part of the map
  /// stays empty, and the place and the way still show.
  Future<void> _load(TileAddress tile) async {
    if (!_asked.add(tile)) return;
    try {
      final bytes = await widget.loadTile(tile);
      if (bytes == null) return;
      final layers = readTile(bytes, _layers);
      if (mounted) setState(() => _tiles[tile] = layers);
    } catch (_) {
      // It stays in _asked: the voice screen builds this many times a second,
      // and each build would ask the home server again.
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, room) {
        final points = [...widget.way, widget.place];
        final window = MapWindow.around(points, room.biggest);
        final shown = window.tiles();
        shown.forEach(_load);
        return ClipRect(
          child: RepaintBoundary(
            child: CustomPaint(
              size: room.biggest,
              painter: _MapPainter(
                window: window,
                tiles: {
                  for (final tile in shown)
                    if (_tiles[tile] != null) tile: _tiles[tile]!,
                },
                place: widget.place,
                way: widget.way,
                colors: isDark ? _MapColors.dark : _MapColors.light,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter({
    required this.window,
    required this.tiles,
    required this.place,
    required this.way,
    required this.colors,
  });
  final MapWindow window;
  final Map<TileAddress, Map<String, List<MapShape>>> tiles;
  final MapPoint place;
  final List<MapPoint> way;
  final _MapColors colors;

  static const _routeColor = Color(0xFFF0603F);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = colors.land);
    for (final tile in tiles.entries) {
      _paintTile(canvas, window.placeTile(tile.key), tile.value);
    }
    _paintWay(canvas);
    _paintNames(canvas, size);
    _paintPin(canvas);
  }

  void _paintTile(
    Canvas canvas,
    Rect square,
    Map<String, List<MapShape>> layers,
  ) {
    canvas.save();
    // A tile's shapes go a little over its edge.
    canvas.clipRect(square);
    for (final shape in layers['landuse'] ?? const <MapShape>[]) {
      final isGreen = _greenKinds.contains(shape.texts['kind']);
      if (isGreen) _fill(canvas, square, shape, colors.park);
    }
    for (final shape in layers['water'] ?? const <MapShape>[]) {
      _fill(canvas, square, shape, colors.water);
    }
    final roads = layers['roads'] ?? const <MapShape>[];
    for (final road in roads) {
      _paintRoad(canvas, square, road, isEdge: true);
    }
    for (final road in roads) {
      _paintRoad(canvas, square, road, isEdge: false);
    }
    canvas.restore();
  }

  void _fill(Canvas canvas, Rect square, MapShape shape, Color color) {
    if (shape.kind != ShapeKind.area) return;
    // An island in a lake is an edge that goes the other way around.
    final path = _path(square, shape)..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _paintRoad(
    Canvas canvas,
    Rect square,
    MapShape road, {
    required bool isEdge,
  }) {
    final width = _roadWidth(road.texts['kind']);
    if (width == null || road.kind != ShapeKind.line) return;
    final isMain = road.texts['kind'] == 'highway';
    final color = isMain ? colors.mainRoad : colors.road;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = isEdge ? colors.roadEdge : color
      ..strokeWidth = isEdge ? width + 1.5 : width;
    canvas.drawPath(_path(square, road), paint);
  }

  /// Null for a road that the small map leaves out, like a railway.
  double? _roadWidth(String? kind) {
    final isNear = window.zoom >= 13;
    return switch (kind) {
      'highway' => isNear ? 6 : 3,
      'major_road' => isNear ? 5 : 2,
      'minor_road' => isNear ? 3.5 : 0.8,
      _ => null,
    };
  }

  Path _path(Rect square, MapShape shape) {
    final path = Path();
    for (final part in shape.parts) {
      final spots = [for (final spot in part) _onScreen(square, spot)];
      path.addPolygon(spots, shape.kind == ShapeKind.area);
    }
    return path;
  }

  Offset _onScreen(Rect square, Offset spot) =>
      square.topLeft + spot.scale(square.width, square.height);

  void _paintWay(Canvas canvas) {
    if (way.isEmpty) return;
    final spots = [for (final point in way) window.place(point)];
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _routeColor
      ..strokeWidth = 5;
    canvas.drawPath(Path()..addPolygon(spots, false), paint);
    canvas.drawCircle(spots.first, 7, Paint()..color = Colors.white);
    canvas.drawCircle(spots.first, 5, Paint()..color = const Color(0xFF2B7DE0));
  }

  /// Writes the names of towns, then of streets, where there is still room.
  void _paintNames(Canvas canvas, Size size) {
    final pin = window.place(place);
    final taken = [
      Rect.fromLTRB(pin.dx - 14, pin.dy - 34, pin.dx + 14, pin.dy),
      if (way.isNotEmpty)
        Rect.fromCircle(center: window.place(way.first), radius: 8),
    ];
    final written = <String>{};
    for (final layer in ['places', 'roads']) {
      for (final tile in tiles.entries) {
        final square = window.placeTile(tile.key);
        for (final shape in tile.value[layer] ?? const <MapShape>[]) {
          final name = shape.texts['name'];
          final spot = _nameSpot(square, shape);
          if (name == null || spot == null || written.contains(name)) continue;
          final words = _words(name, isTown: layer == 'places');
          final box = Rect.fromCenter(
            center: spot,
            width: words.width + 6,
            height: words.height + 2,
          );
          final fits =
              (Offset.zero & size).contains(box.topLeft) &&
              (Offset.zero & size).contains(box.bottomRight) &&
              !taken.any(box.overlaps);
          if (!fits) continue;
          words.paint(canvas, box.topLeft + const Offset(3, 1));
          taken.add(box);
          written.add(name);
        }
      }
    }
  }

  /// Where a name goes: on a town's point, or in the middle of a street. Null
  /// for a shape that gets no name at this zoom.
  Offset? _nameSpot(Rect square, MapShape shape) {
    if (shape.parts.isEmpty || shape.parts.first.isEmpty) return null;
    final part = shape.parts.first;
    if (shape.kind == ShapeKind.point) return _onScreen(square, part.first);
    final isStreet = shape.kind == ShapeKind.line && window.zoom >= 14;
    if (!isStreet || _roadWidth(shape.texts['kind']) == null) return null;
    return _onScreen(square, part[part.length ~/ 2]);
  }

  TextPainter _words(String name, {required bool isTown}) => TextPainter(
    text: TextSpan(
      text: name,
      style: TextStyle(
        fontFamily: 'Nunito',
        fontSize: isTown ? 12 : 10,
        fontWeight: isTown ? FontWeight.w800 : FontWeight.w600,
        color: colors.label,
        shadows: [
          for (final side in const [Offset(1, 1), Offset(-1, -1)])
            Shadow(color: colors.land, offset: side, blurRadius: 2),
        ],
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();

  /// The pin's point is on the place.
  void _paintPin(Canvas canvas) {
    final tip = window.place(place);
    final head = tip.translate(0, -20);
    final body = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(head.dx - 9, head.dy + 5)
      ..lineTo(head.dx + 9, head.dy + 5)
      ..close()
      ..addOval(Rect.fromCircle(center: head, radius: 11));
    canvas.drawPath(body, Paint()..color = const Color(0xFFB5401F));
    canvas.drawCircle(head, 4.5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_MapPainter old) => true;
}
