// The day and the time of an event, in words.
import 'package:material_ui/material_ui.dart';

import 'look.dart';
import 'proposal_actions.dart';

/// The day and the time of an event: "Tue, Jan 5, 3:00 PM to 4:00 PM".
String eventTime(BuildContext context, Map<String, dynamic> content) {
  final start = '${content['start']}';
  final end = content['end'] as String?;
  final isAllDay = content['all_day'] == true;
  final first = isAllDay
      ? '${_day(context, start)}, all day'
      : '${_day(context, start)}, ${_time(context, start)}';
  if (end == null || end == start) return first;
  if (isAllDay) {
    return '${_day(context, start)} to ${_day(context, end)}, all day';
  }
  final endsSameDay = end.substring(0, 10) == start.substring(0, 10);
  if (endsSameDay) return '$first to ${_time(context, end)}';
  return '$first to ${_day(context, end)}, ${_time(context, end)}';
}

/// The day of a clock time, such as "Tue, Jan 5".
String _day(BuildContext context, String clockTime) =>
    MaterialLocalizations.of(context)
        .formatMediumDate(DateTime.parse(clockTime));

String _time(BuildContext context, String clockTime) =>
    // Read as UTC, so the phone's own clock change cannot move the hour.
    phoneTime(context, TimeOfDay.fromDateTime(DateTime.parse('${clockTime}Z')));

/// The same for times from Kevin Calendar, which ends a whole day on the day
/// after it.
String calendarTime(BuildContext context, Map<String, dynamic> times) {
  if (times['all_day'] != true) return eventTime(context, times);
  final lastDay = minutesLater('${times['end']}T00:00', -24 * 60);
  return eventTime(context, {...times, 'end': lastDay.substring(0, 10)});
}
