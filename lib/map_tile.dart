// Reads the map tiles of Kevin Maps, for the small map on a place card
// (small_map.dart).
//
// A tile is a square of the map, in the "vector tile" format:
// https://github.com/mapbox/vector-tile-spec/tree/master/2.1. Only what the
// small map draws is read: the shapes, and the texts that name them.
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

/// What a shape is.
enum ShapeKind { point, line, area }

/// One thing on the map, like a road or a lake.
class MapShape {
  const MapShape(this.kind, this.texts, this.parts);
  final ShapeKind kind;

  /// Its texts, like "name": "Main Street" and "kind": "minor_road".
  final Map<String, String> texts;

  /// Its lines, or the edges of an area, from 0 to 1 across the tile.
  final List<List<Offset>> parts;
}

/// The shapes of a tile for each layer in [wanted], like "roads". Throws a
/// [FormatException] when the bytes are no tile.
Map<String, List<MapShape>> readTile(Uint8List bytes, Set<String> wanted) {
  final layers = <String, List<MapShape>>{};
  try {
    final tile = _Fields(bytes);
    while (tile.next()) {
      if (tile.number != 3) continue;
      final layer = _Layer(tile.bytes);
      if (wanted.contains(layer.name)) layers[layer.name] = layer.shapes();
    }
  } on RangeError {
    throw const FormatException('not a map tile');
  }
  return layers;
}

class _Layer {
  _Layer(Uint8List bytes) {
    final fields = _Fields(bytes);
    while (fields.next()) {
      switch (fields.number) {
        case 1:
          name = utf8.decode(fields.bytes);
        case 2:
          _features.add(fields.bytes);
        case 3:
          _keys.add(utf8.decode(fields.bytes));
        case 4:
          _values.add(_readText(fields.bytes));
        case 5:
          _extent = fields.value;
      }
    }
  }

  String name = '';
  int _extent = 4096;
  final _features = <Uint8List>[];
  final _keys = <String>[];
  final _values = <String?>[];

  List<MapShape> shapes() => [for (final f in _features) _readShape(f)];

  /// A value can also be a number, which the small map does not need.
  String? _readText(Uint8List bytes) {
    final fields = _Fields(bytes);
    while (fields.next()) {
      if (fields.number == 1) return utf8.decode(fields.bytes);
    }
    return null;
  }

  MapShape _readShape(Uint8List bytes) {
    var kind = ShapeKind.point;
    var texts = const <String, String>{};
    var parts = const <List<Offset>>[];
    final fields = _Fields(bytes);
    while (fields.next()) {
      switch (fields.number) {
        case 2:
          texts = _readTexts(_Fields(fields.bytes).allNumbers());
        case 3:
          kind = switch (fields.value) {
            2 => ShapeKind.line,
            3 => ShapeKind.area,
            _ => ShapeKind.point,
          };
        case 4:
          parts = _readParts(_Fields(fields.bytes).allNumbers());
      }
    }
    return MapShape(kind, texts, parts);
  }

  /// The tags are pairs of places in the lists of keys and values.
  Map<String, String> _readTexts(List<int> tags) {
    final texts = <String, String>{};
    for (var i = 0; i + 1 < tags.length; i += 2) {
      final value = _values[tags[i + 1]];
      if (value != null) texts[_keys[tags[i]]] = value;
    }
    return texts;
  }

  /// Follows the pen: "move to" starts a part, and "line to" goes on. "Close"
  /// needs no step, because the edge of an area closes when it is filled.
  List<List<Offset>> _readParts(List<int> steps) {
    const moveTo = 1, lineTo = 2;
    final parts = <List<Offset>>[];
    var x = 0, y = 0, i = 0;
    while (i < steps.length) {
      final command = steps[i] & 7, count = steps[i] >> 3;
      i++;
      if (command != moveTo && command != lineTo) continue;
      for (var n = 0; n < count; n++) {
        x += _withSign(steps[i++]);
        y += _withSign(steps[i++]);
        if (command == moveTo) parts.add([]);
        parts.last.add(Offset(x / _extent, y / _extent));
      }
    }
    return parts;
  }

  int _withSign(int number) => (number >> 1) ^ -(number & 1);
}

/// The fields of one protobuf message, one after the other.
class _Fields {
  _Fields(this._all);
  final Uint8List _all;
  int _at = 0;

  /// The field's number, and what it holds: [value] or [bytes].
  int number = 0;
  int value = 0;
  Uint8List bytes = Uint8List(0);

  /// Goes to the next field. False at the end.
  bool next() {
    if (_at >= _all.length) return false;
    final tag = _readNumber();
    number = tag >> 3;
    switch (tag & 7) {
      case 0:
        value = _readNumber();
      case 1:
        _at += 8;
      case 2:
        final length = _readNumber();
        bytes = Uint8List.sublistView(_all, _at, _at + length);
        _at += length;
      case 5:
        _at += 4;
      default:
        throw const FormatException('not a map tile');
    }
    return true;
  }

  /// All that is left, as a plain list of numbers.
  List<int> allNumbers() {
    final numbers = <int>[];
    while (_at < _all.length) {
      numbers.add(_readNumber());
    }
    return numbers;
  }

  /// Seven bits in each byte, the lowest first.
  int _readNumber() {
    var number = 0, shift = 0;
    while (true) {
      final byte = _all[_at++];
      number |= (byte & 0x7f) << shift;
      if (byte < 0x80) return number;
      shift += 7;
    }
  }
}
