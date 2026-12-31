// When a place is open in a usual week, as Kevin Maps knows it. Holidays can
// differ.
import 'package:material_ui/material_ui.dart';

class OpeningHours {
  const OpeningHours._(this._week);

  /// Seven days from Monday on. Each has its open times as minutes after
  /// midnight. A night that goes on after midnight has more than 24 hours.
  final List<List<(int, int)>> _week;

  /// Null when [json] is not a whole week, or the place never opens.
  static OpeningHours? from(Object? json) {
    if (json is! List || json.length != DateTime.daysPerWeek) return null;
    final week = <List<(int, int)>>[];
    for (final day in json) {
      if (day is! List) return null;
      final spans = <(int, int)>[];
      for (final span in day) {
        if (span is! List || span.length != 2) return null;
        final opens = span[0], closes = span[1];
        if (opens is! int || closes is! int || closes <= opens) return null;
        spans.add((opens, closes));
      }
      week.add(spans);
    }
    if (week.every((day) => day.isEmpty)) return null;
    return OpeningHours._(week);
  }

  /// Says whether it is open, like "Open until 9:00 PM" or "Closed. Opens
  /// Thu, Dec 31, 8:00 AM".
  String describe(BuildContext context, DateTime now) {
    final closesAt = _closesAt(now);
    final nextWeek = DateTime(now.year, now.month, now.day + 7);
    if (closesAt != null && !closesAt.isBefore(nextWeek)) return 'Always open';
    if (closesAt != null) return 'Open until ${_time(context, closesAt)}';
    final opensAt = _spans(now).map((span) => span.$1).firstWhere(now.isBefore);
    final time = _time(context, opensAt);
    if (DateUtils.isSameDay(opensAt, now)) return 'Closed. Opens at $time';
    final day = MaterialLocalizations.of(context).formatMediumDate(opensAt);
    return 'Closed. Opens $day, $time';
  }

  String _time(BuildContext context, DateTime time) =>
      TimeOfDay.fromDateTime(time).format(context);

  /// When it closes, or null when it is closed now. One open time can go on in
  /// the next one, like a day of 24 hours.
  DateTime? _closesAt(DateTime now) {
    var closesAt = now;
    for (final (opens, closes) in _spans(now)) {
      if (!opens.isAfter(closesAt) && closes.isAfter(closesAt)) {
        closesAt = closes;
      }
    }
    return closesAt == now ? null : closesAt;
  }

  /// All open times from yesterday until this day next week, in order.
  List<(DateTime, DateTime)> _spans(DateTime now) {
    final spans = <(DateTime, DateTime)>[];
    for (var days = -1; days <= DateTime.daysPerWeek; days++) {
      final day = DateTime(now.year, now.month, now.day + days);
      for (final (opens, closes) in _week[day.weekday - 1]) {
        // By the clock, because a day can have 23 or 25 hours.
        spans.add((
          DateTime(day.year, day.month, day.day, 0, opens),
          DateTime(day.year, day.month, day.day, 0, closes),
        ));
      }
    }
    spans.sort((a, b) => a.$1.compareTo(b.$1));
    return spans;
  }
}
