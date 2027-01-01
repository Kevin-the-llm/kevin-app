// Offline Kevin's answer about the day, from the copy on this phone. The app
// writes it, not the model, so no time in it can be made up.
import 'package:material_ui/material_ui.dart';

import 'day_ask.dart';
import 'day_copy.dart';
import 'look.dart';

/// How many days "what's on my calendar" shows.
const _daysWithoutDay = 7;
const _mostTasks = 30;

/// The server lists only the reminders of the coming week.
const _reminderDays = 7;

/// The answer to [ask], as Markdown.
String dayAnswer(
  BuildContext context,
  DayAsk ask,
  DayCopy? copy,
  DateTime now,
) {
  if (copy == null) {
    return 'Your calendar, tasks and reminders are not saved on this phone '
        'yet. That needs a connection once.';
  }
  final today = DateTime(now.year, now.month, now.day);
  final firstDay = ask.firstDay ?? today;
  final dayCount = ask.firstDay == null ? _daysWithoutDay : ask.dayCount;
  final parts = <String>[];
  if (ask.topic == DayTopic.everything || ask.topic == DayTopic.events) {
    parts.add(_eventsPart(context, copy, firstDay, dayCount));
  }
  if (ask.topic == DayTopic.everything || ask.topic == DayTopic.tasks) {
    parts.add(_tasksPart(context, ask, copy, today));
  }
  if (ask.topic == DayTopic.everything || ask.topic == DayTopic.reminders) {
    parts.add(_remindersPart(context, ask, copy, now));
  }
  final savedAt =
      '${_dayName(context, copy.savedAt)}, '
      '${_time(context, copy.savedAt)}';
  parts.add('Saved on this phone $savedAt. Later changes are not in it.');
  return parts.join('\n\n');
}

String _eventsPart(
  BuildContext context,
  DayCopy copy,
  DateTime firstDay,
  int dayCount,
) {
  final events = copy.events;
  if (events == null) return 'There is no calendar to show for this account.';
  final lines = <String>[];
  var isCutShort = false;
  for (var i = 0; i < dayCount; i++) {
    final day = DateTime(firstDay.year, firstDay.month, firstDay.day + i);
    if (!day.isBefore(copy.endDay)) {
      isCutShort = true;
      break;
    }
    final dayLines = [
      for (final event in events)
        if (isEventOn(event, day)) '- ${_eventLine(context, event, day)}',
    ];
    if (dayLines.isEmpty) continue;
    lines.add('**${_dayName(context, day)}**\n\n${dayLines.join('\n')}');
  }
  if (isCutShort) {
    final lastDay = copy.endDay.subtract(const Duration(hours: 12));
    lines.add('The saved calendar ends on ${_dayName(context, lastDay)}.');
  }
  if (lines.isNotEmpty) return lines.join('\n\n');
  final lastDay = DateTime(
    firstDay.year,
    firstDay.month,
    firstDay.day + dayCount - 1,
  );
  final days = dayCount == 1
      ? _dayName(context, firstDay)
      : '${_dayName(context, firstDay)} to ${_dayName(context, lastDay)}';
  return 'No events: $days.';
}

/// True when any part of [event] is on [day].
bool isEventOn(DayEvent event, DateTime day) {
  final nextDay = DateTime(day.year, day.month, day.day + 1);
  if (!event.start.isBefore(nextDay)) return false;
  // An event without a length still happens on its day.
  return event.end.isAfter(day) || !event.start.isBefore(day);
}

/// "9:00 AM to 10:00 AM: Team sync (Room 4)".
String _eventLine(BuildContext context, DayEvent event, DateTime day) {
  final place = event.location.isEmpty ? '' : ' (${_plain(event.location)})';
  return '${eventTime(context, event, day)}: ${_plain(event.title)}$place';
}

/// "9:00 AM to 10:00 AM", or the part of it that is on [day].
String eventTime(BuildContext context, DayEvent event, DateTime day) {
  final nextDay = DateTime(day.year, day.month, day.day + 1);
  final startsBefore = event.start.isBefore(day);
  final endsAfter = event.end.isAfter(nextDay);
  if (event.isAllDay || (startsBefore && endsAfter)) return 'All day';
  if (startsBefore) return 'Until ${_time(context, event.end)}';
  if (endsAfter) return 'From ${_time(context, event.start)}';
  return '${_time(context, event.start)} to ${_time(context, event.end)}';
}

String _tasksPart(
  BuildContext context,
  DayAsk ask,
  DayCopy copy,
  DateTime today,
) {
  final tasks = copy.tasks;
  if (tasks == null) return 'There are no tasks to show for this account.';
  final wanted = [
    for (final task in tasks)
      if (_isTaskWanted(task, ask, today)) task,
  ];
  if (wanted.isEmpty) {
    return ask.firstDay == null ? 'No open tasks.' : 'No tasks for then.';
  }
  wanted.sort((a, b) => taskOrder(a).compareTo(taskOrder(b)));
  final lines = [
    for (final task in wanted.take(_mostTasks))
      '- ${_plain(task.title)}${_taskTime(context, task)}',
  ];
  if (wanted.length > _mostTasks) {
    lines.add('- and ${wanted.length - _mostTasks} more');
  }
  return '**Tasks**\n\n${lines.join('\n')}';
}

/// Late tasks are still to do, so they count for today.
bool _isTaskWanted(DayTask task, DayAsk ask, DateTime today) {
  final firstDay = ask.firstDay;
  if (firstDay == null) return true;
  final day = task.day;
  if (day == null) return false;
  final lastDay = DateTime(
    firstDay.year,
    firstDay.month,
    firstDay.day + ask.dayCount - 1,
  );
  if (day.compareTo(dateText(lastDay)) > 0) return false;
  return firstDay == today || day.compareTo(dateText(firstDay)) >= 0;
}

/// By day and time. Those without a time come after the others of their day,
/// and those without a day come last.
String taskOrder(DayTask task) =>
    '${task.day ?? '9999-99-99'} ${task.time ?? '99:99'}';

/// " (Mon, Jan 4, 6:00 PM)", or nothing for a task without a day.
String _taskTime(BuildContext context, DayTask task) {
  final day = task.day;
  if (day == null) return '';
  final dayName = _dayName(context, DateTime.parse(day));
  if (task.date == null) return ' (due $dayName)';
  final time = task.time;
  if (time == null) return ' ($dayName)';
  return ' ($dayName, ${_time(context, DateTime.parse('${day}T$time'))})';
}

String _remindersPart(
  BuildContext context,
  DayAsk ask,
  DayCopy copy,
  DateTime now,
) {
  final firstDay = ask.firstDay ?? now;
  // Without a day the question is about all reminders.
  final endDay = ask.firstDay == null
      ? null
      : DateTime(firstDay.year, firstDay.month, firstDay.day + ask.dayCount);
  final lines = <String>[];
  for (final reminder in copy.reminders) {
    final at = reminder.at;
    if (at.isBefore(now) || at.isBefore(firstDay)) continue;
    if (endDay != null && !at.isBefore(endDay)) continue;
    final time = '${_dayName(context, at)}, ${_time(context, at)}';
    lines.add('- $time: ${_plain(reminder.text)}');
  }
  final parts = <String>[];
  if (lines.isNotEmpty) parts.add('**Reminders**\n\n${lines.join('\n')}');
  final savedUntil = copy.savedAt.add(const Duration(days: _reminderDays));
  if (lines.isEmpty && firstDay.isBefore(savedUntil)) {
    parts.add('No reminders.');
  }
  if (endDay == null || endDay.isAfter(savedUntil)) {
    final lastDay = _dayName(context, savedUntil);
    parts.add('Reminders are saved only until $lastDay.');
  }
  return parts.join('\n\n');
}

String _dayName(BuildContext context, DateTime day) =>
    MaterialLocalizations.of(context).formatMediumDate(day);

String _time(BuildContext context, DateTime moment) =>
    phoneTime(context, TimeOfDay.fromDateTime(moment));

/// Other people can write a title, so none of its signs may work as Markdown.
String _plain(String text) => text
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAllMapped(
      RegExp(r'[\\`*_{}\[\]()#+\-.!|<>~&:]'),
      (m) => '\\${m[0]}',
    );
