// The drive from this phone to a place, as Kevin Maps works it out.
import 'place_card.dart';

class PlaceTrip {
  const PlaceTrip(this.duration, this.meters, this.line);

  /// With the traffic of now, as far as the home server knows it.
  final Duration duration;
  final double meters;

  /// The way on the map, from the phone to the place.
  final List<MapPoint> line;

  /// Reads the best route of an answer to POST /v1/routes. Null when it has
  /// none.
  static PlaceTrip? from(Object? answer) {
    if (answer is! Map) return null;
    final routes = answer['routes'];
    if (routes is! List || routes.isEmpty) return null;
    final best = routes.first;
    if (best is! Map) return null;
    final seconds = best['duration'], meters = best['distance'];
    final shape = best['geometry'];
    if (seconds is! num || meters is! num || shape is! String) return null;
    return PlaceTrip(
      Duration(seconds: seconds.round() + _addedSeconds(answer['events'])),
      meters.toDouble(),
      readLine(shape),
    );
  }

  /// How much longer traffic jams make the best route.
  static int _addedSeconds(Object? events) {
    if (events is! List || events.isEmpty) return 0;
    final onBestRoute = events.first;
    if (onBestRoute is! List) return 0;
    var seconds = 0;
    for (final event in onBestRoute) {
      final added = event is Map ? event['added_seconds'] : null;
      if (added is num) seconds += added.round();
    }
    return seconds;
  }

  /// "18 min · 12 mi".
  String get label => '$_time · $_miles';

  String get _time {
    final minutes = (duration.inSeconds / 60).ceil();
    if (minutes < 60) return '$minutes min';
    return '${minutes ~/ 60} h ${minutes % 60} min';
  }

  String get _miles {
    final miles = meters / 1609.344;
    return '${miles.toStringAsFixed(miles < 10 ? 1 : 0)} mi';
  }
}

/// Reads the text that a route's line is packed in: steps from point to point,
/// latitude first, in millionths of a degree.
/// The format: https://developers.google.com/maps/documentation/utilities/polylinealgorithm
List<MapPoint> readLine(String text) {
  final points = <MapPoint>[];
  final steps = _readNumbers(text);
  var latitude = 0, longitude = 0;
  for (var i = 0; i + 1 < steps.length; i += 2) {
    latitude += steps[i];
    longitude += steps[i + 1];
    points.add(MapPoint(latitude / 1e6, longitude / 1e6));
  }
  return points;
}

/// Each letter holds 5 bits of a number, the lowest first, and a sixth bit
/// that says whether more follow. An odd number stands for a negative one.
List<int> _readNumbers(String text) {
  final numbers = <int>[];
  var number = 0, shift = 0;
  for (final letter in text.codeUnits) {
    final bits = letter - 63;
    number |= (bits & 0x1f) << shift;
    shift += 5;
    if (bits >= 0x20) continue;
    numbers.add(number.isOdd ? ~(number >> 1) : number >> 1);
    number = 0;
    shift = 0;
  }
  return numbers;
}
