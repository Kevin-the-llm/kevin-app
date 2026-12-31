// Which part of the world a small map shows, and which tiles it needs.
import 'dart:math' as math;
import 'dart:ui';

import 'place_card.dart';

/// One square of the map at one zoom.
typedef TileAddress = ({int zoom, int x, int y});

/// How wide a tile is on the screen at its own zoom.
const _tileSize = 512.0;

/// Kevin Maps has no tiles beyond this zoom.
const _mostZoom = 15;

/// Near enough to see the house and the streets around it.
const _closestZoom = 15.0;

class MapWindow {
  MapWindow._(this.size, this._center, this.zoom);

  /// The part of the world that shows all [points], with [margin] around them.
  factory MapWindow.around(
    List<MapPoint> points,
    Size size, {
    double margin = 38,
  }) {
    final spots = [for (final point in points) _onWorld(point)];
    var bounds = Rect.fromPoints(spots.first, spots.first);
    for (final spot in spots) {
      bounds = bounds.expandToInclude(Rect.fromPoints(spot, spot));
    }
    final room = Size(size.width - 2 * margin, size.height - 2 * margin);
    // The number of screen points that the whole world gets.
    final scale = math.min(
      room.width / math.max(bounds.width, 1e-9),
      room.height / math.max(bounds.height, 1e-9),
    );
    final zoom = math.log(scale / _tileSize) / math.ln2;
    return MapWindow._(size, bounds.center, zoom.clamp(0.0, _closestZoom));
  }

  final Size size;
  final double zoom;

  /// The middle, from 0 to 1 across the flat map of the world.
  final Offset _center;

  double get _worldSize => _tileSize * math.pow(2, zoom);

  /// Where a point is on the screen.
  Offset place(MapPoint point) => _toScreen(_onWorld(point));

  /// Where a tile is on the screen.
  Rect placeTile(TileAddress tile) {
    final across = math.pow(2, tile.zoom).toDouble();
    final corner = _toScreen(Offset(tile.x / across, tile.y / across));
    final side = _worldSize / across;
    return corner & Size(side, side);
  }

  /// The tiles that cover the window.
  List<TileAddress> tiles() {
    // One zoom closer than needed, because the small map has few names and so
    // has room for more roads.
    final tileZoom = (zoom.floor() + 1).clamp(0, _mostZoom);
    final across = 1 << tileZoom;
    final half = Offset(size.width, size.height) / (2 * _worldSize);
    final first = (_center - half) * across.toDouble();
    final last = (_center + half) * across.toDouble();
    final found = <TileAddress>[];
    for (var x = first.dx.floor(); x <= last.dx.floor(); x++) {
      for (var y = first.dy.floor(); y <= last.dy.floor(); y++) {
        final isOnMap = x >= 0 && y >= 0 && x < across && y < across;
        if (isOnMap) found.add((zoom: tileZoom, x: x, y: y));
      }
    }
    return found;
  }

  Offset _toScreen(Offset spot) =>
      size.center(Offset.zero) + (spot - _center) * _worldSize;

  /// The flat map that all web maps use ("Web Mercator").
  static Offset _onWorld(MapPoint point) {
    final latitude = point.latitude * math.pi / 180;
    final north = math.log(math.tan(math.pi / 4 + latitude / 2));
    return Offset(point.longitude / 360 + 0.5, 0.5 - north / (2 * math.pi));
  }
}
