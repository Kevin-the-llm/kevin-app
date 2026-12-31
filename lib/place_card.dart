// The place card in Kevin's answer (the server's look_up_place tool).
//
// Like the weather card, it comes from the tool's own output, never from
// Kevin's words. The first line of that output is a fixed form:
//   {"device":"place","name":"Oak Dental","category":"Dentist",
//    "address":"12 Main St, Ames, IA 50010","phone":..,"website":..,
//    "latitude":..,"longitude":..,"hours":[[[480,1020]],..]|null,
//    "at_address":[{"name":..,"category":..}],"nearby":[..]}
// The route is not in it: the app asks Kevin Maps for that (place_trip.dart).
import 'dart:convert';

import 'link.dart';
import 'opening_hours.dart';

/// The chat tool that gives this card.
const placeTool = 'look_up_place';

/// A point on the map.
class MapPoint {
  const MapPoint(this.latitude, this.longitude);
  final double latitude, longitude;

  /// Null when [json] has no real position.
  static MapPoint? from(Object? json) {
    if (json is! Map) return null;
    final latitude = json['latitude'], longitude = json['longitude'];
    if (latitude is! num || longitude is! num) return null;
    // The flat map ends at 85 degrees.
    if (latitude.abs() > 85 || longitude.abs() > 180) return null;
    return MapPoint(latitude.toDouble(), longitude.toDouble());
  }

  Map<String, double> toJson() => {
    'latitude': latitude,
    'longitude': longitude,
  };
}

/// Another place on the card, like a shop near the house.
class OtherPlace {
  const OtherPlace(this.name, this.category);
  final String name, category;
}

class PlaceCard {
  const PlaceCard({
    required this.name,
    required this.address,
    required this.point,
    this.category = '',
    this.phone = '',
    this.website,
    this.hours,
    this.atAddress = const [],
    this.nearby = const [],
  });
  final String name, address, category, phone;
  final MapPoint point;
  final Uri? website;

  /// Null when the map does not know them.
  final OpeningHours? hours;

  /// The businesses in the same house.
  final List<OtherPlace> atAddress;
  final List<OtherPlace> nearby;
}

const _maxOthers = 5;

String _line(Object? value, int max) {
  final line = '${value ?? ''}'
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ')
      .trim();
  return line.length > max ? line.substring(0, max) : line;
}

List<OtherPlace> _others(Object? list) {
  final others = <OtherPlace>[];
  if (list is! List) return others;
  for (final json in list.take(_maxOthers)) {
    if (json is! Map) continue;
    final name = _line(json['name'], 80);
    if (name.isEmpty) continue;
    others.add(OtherPlace(name, _line(json['category'], 40)));
  }
  return others;
}

/// The card in one tool output, or null when it holds none.
PlaceCard? placeCard(String toolOutput) {
  final first = toolOutput.split('\n').first.trim();
  if (!first.startsWith('{')) return null;
  Object? form;
  try {
    form = jsonDecode(first);
  } on FormatException {
    return null;
  }
  if (form is! Map || form['device'] != 'place') return null;
  final name = _line(form['name'], 120);
  final point = MapPoint.from(form);
  if (name.isEmpty || point == null) return null;
  return PlaceCard(
    name: name,
    address: _line(form['address'], 200),
    point: point,
    category: _line(form['category'], 60),
    phone: _line(form['phone'], 30).replaceAll(RegExp('[^0-9+]'), ''),
    website: webAddress(_line(form['website'], 300)),
    hours: OpeningHours.from(form['hours']),
    atAddress: _others(form['at_address']),
    nearby: _others(form['nearby']),
  );
}
