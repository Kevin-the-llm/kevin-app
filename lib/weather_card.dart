// The weather card in Kevin's answer (the server's show_weather tool).
//
// Like the store card (app_card.dart), it comes from the tool's own output,
// never from Kevin's words. The first line of that output is a fixed form:
//   {"device":"weather","place":"Ankeny, IA","unit":"F","span":"hours"|"days",
//    "now":{"temp":..,"sky":..,"text":..,"day":..},
//    "days":[{"at":"2026-12-24","sky":..,"text":..,"high":..,"low":..,
//             "chance":..,"wind":..,"from":"W"}],
//    "hours":[{"at":"2026-12-24T12:00","sky":..,"day":..,"temp":..,
//              "chance":..,"wind":..,"from":"W"}]}
// "now" is there only when the card starts today, "hours" only for one day.
import 'dart:convert';

/// The chat tool that gives this card.
const weatherTool = 'show_weather';

/// The pictures a card can show. "partly" is the sun behind a cloud.
enum CardSky { clear, partly, cloudy, rain, snow, storm, fog, wind }

/// What the weather is at this moment.
class WeatherNow {
  const WeatherNow(this.temp, this.sky, this.text, {this.isDay = true});
  final num temp;
  final CardSky sky;
  final String text;
  final bool isDay;
}

/// One day of the forecast.
class WeatherDay {
  const WeatherDay({
    required this.date,
    required this.sky,
    required this.text,
    required this.high,
    required this.low,
    required this.chance,
    required this.wind,
    required this.windFrom,
  });
  final DateTime date;
  final CardSky sky;
  final String text;
  final num high, low;
  final int chance; // of rain or snow, in percent
  final num wind; // miles per hour
  final String windFrom; // "W", "NE" or empty
}

/// One hour of the forecast.
class WeatherHour {
  const WeatherHour({
    required this.time,
    required this.sky,
    required this.isDay,
    required this.temp,
    required this.chance,
    required this.wind,
    required this.windFrom,
  });
  final DateTime time;
  final CardSky sky;
  final bool isDay;
  final num temp;
  final int chance;
  final num wind;
  final String windFrom;
}

class WeatherCard {
  const WeatherCard({
    required this.place,
    required this.days,
    this.hours = const [],
    this.now,
  });
  final String place; // empty on a locked phone
  final List<WeatherDay> days; // never empty
  final List<WeatherHour> hours;
  final WeatherNow? now;

  /// Hour by hour for one day, day by day for more.
  bool get hourly => hours.isNotEmpty;
}

const _maxDays = 16;
const _maxHours = 48;
const _windSides = {'N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'};

String _line(Object? value, int max) {
  final line = '${value ?? ''}'
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ')
      .trim();
  return line.length > max ? line.substring(0, max) : line;
}

/// The picture with this name. A name from a newer server shows as a cloud.
CardSky _sky(Object? name) {
  for (final sky in CardSky.values) {
    if (sky.name == name) return sky;
  }
  return CardSky.cloudy;
}

int _chance(Object? value) => value is num ? value.round().clamp(0, 100) : 0;

num _wind(Object? value) => value is num && value > 0 ? value : 0;

String _windFrom(Object? value) => _windSides.contains(value) ? '$value' : '';

WeatherNow? _now(Object? json) {
  if (json is! Map) return null;
  final temp = json['temp'];
  if (temp is! num) return null;
  return WeatherNow(
    temp,
    _sky(json['sky']),
    _line(json['text'], 40),
    isDay: json['day'] != false,
  );
}

WeatherDay? _day(Object? json) {
  if (json is! Map) return null;
  final date = DateTime.tryParse('${json['at']}');
  final high = json['high'], low = json['low'];
  if (date == null || high is! num || low is! num) return null;
  return WeatherDay(
    date: date,
    sky: _sky(json['sky']),
    text: _line(json['text'], 40),
    high: high,
    low: low,
    chance: _chance(json['chance']),
    wind: _wind(json['wind']),
    windFrom: _windFrom(json['from']),
  );
}

WeatherHour? _hour(Object? json) {
  if (json is! Map) return null;
  final time = DateTime.tryParse('${json['at']}');
  final temp = json['temp'];
  if (time == null || temp is! num) return null;
  return WeatherHour(
    time: time,
    sky: _sky(json['sky']),
    isDay: json['day'] != false,
    temp: temp,
    chance: _chance(json['chance']),
    wind: _wind(json['wind']),
    windFrom: _windFrom(json['from']),
  );
}

/// The items of a list that [read] understands, at most [max].
List<T> _items<T>(Object? list, T? Function(Object?) read, int max) {
  final items = <T>[];
  if (list is! List) return items;
  for (final json in list) {
    if (items.length == max) break;
    final item = read(json);
    if (item != null) items.add(item);
  }
  return items;
}

/// The card in one tool output, or null when it holds none.
WeatherCard? weatherCard(String toolOutput) {
  final first = toolOutput.split('\n').first.trim();
  if (!first.startsWith('{')) return null;
  Object? form;
  try {
    form = jsonDecode(first);
  } on FormatException {
    return null;
  }
  // The server always sends Fahrenheit; the card itself can show Celsius.
  if (form is! Map || form['device'] != 'weather' || form['unit'] != 'F') {
    return null;
  }
  final days = _items(form['days'], _day, _maxDays);
  if (days.isEmpty) return null;
  return WeatherCard(
    place: _line(form['place'], 60),
    days: days,
    hours: _items(form['hours'], _hour, _maxHours),
    now: _now(form['now']),
  );
}
