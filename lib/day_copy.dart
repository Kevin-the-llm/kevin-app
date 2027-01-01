// The coming days, saved on this phone for offline Kevin: events, open tasks
// and reminders. Only while offline Kevin is on. Sealed like the login, and
// deleted when he is turned off or the person signs out.
import 'dart:convert';

import 'api.dart';
import 'offline_model.dart';
import 'shared_login.dart';
import 'store.dart';

/// Today and the 14 days after it.
const _daysToSave = 15;

/// The background check runs every 15 minutes.
const _freshFor = Duration(minutes: 10);

class DayEvent {
  const DayEvent({
    required this.title,
    required this.location,
    required this.isAllDay,
    required this.start,
    required this.end,
  });
  final String title;
  final String location;
  final bool isAllDay;

  /// On this phone's clock. An all-day event ends at the start of the day
  /// after it.
  final DateTime start;
  final DateTime end;

  Map<String, dynamic> toJson() => {
    'title': title,
    'location': location,
    'all_day': isAllDay,
    'start': _momentJson(start, isAllDay: isAllDay),
    'end': _momentJson(end, isAllDay: isAllDay),
  };

  /// Reads Kevin Calendar's events too: the names are the same.
  static DayEvent fromJson(Map<String, dynamic> json) => DayEvent(
    title: withoutDirectionMarks('${json['title']}'),
    location: withoutDirectionMarks('${json['location'] ?? ''}'),
    isAllDay: json['all_day'] == true,
    start: DateTime.parse('${json['start']}').toLocal(),
    end: DateTime.parse('${json['end']}').toLocal(),
  );
}

/// An all-day event is a date, so it stays on its day in another time zone.
String _momentJson(DateTime moment, {required bool isAllDay}) =>
    isAllDay ? dateText(moment) : moment.toUtc().toIso8601String();

/// "2027-01-04".
String dateText(DateTime day) => day.toIso8601String().substring(0, 10);

class DayTask {
  const DayTask({required this.title, this.date, this.time, this.deadline});
  final String title;

  /// "2027-01-04", or null.
  final String? date;
  final String? deadline;

  /// "18:00", or null.
  final String? time;

  /// The day it is about: its own, or else its deadline.
  String? get day => date ?? deadline;

  Map<String, dynamic> toJson() => {
    'title': title,
    'date': date,
    'time': time,
    'deadline': deadline,
  };

  /// Reads Kevin Tasks' tasks too: the names are the same.
  static DayTask fromJson(Map<String, dynamic> json) => DayTask(
    title: withoutDirectionMarks('${json['title']}'),
    date: json['date'] as String?,
    time: json['time'] as String?,
    deadline: json['deadline'] as String?,
  );
}

class DayCopy {
  const DayCopy({
    required this.savedAt,
    required this.events,
    required this.tasks,
    required this.reminders,
  });
  final DateTime savedAt;

  /// Null when this home has no Kevin Calendar, or this account may not use
  /// it. The same for [tasks] and Kevin Tasks.
  final List<DayEvent>? events;
  final List<DayTask>? tasks;
  final List<Reminder> reminders;

  /// The first day that is not in the copy.
  DateTime get endDay =>
      DateTime(savedAt.year, savedAt.month, savedAt.day + _daysToSave);

  Map<String, dynamic> toJson() => {
    'saved_at': savedAt.toUtc().toIso8601String(),
    'events': events,
    'tasks': tasks,
    'reminders': [
      for (final reminder in reminders)
        {
          'id': reminder.id,
          'at': reminder.at.toUtc().toIso8601String(),
          'text': reminder.text,
        },
    ],
  };

  static DayCopy fromJson(Map<String, dynamic> json) => DayCopy(
    savedAt: DateTime.parse(json['saved_at'] as String).toLocal(),
    events: _readList(json['events'], DayEvent.fromJson),
    tasks: _readList(json['tasks'], DayTask.fromJson),
    reminders: _readList(json['reminders'], (item) => Reminder.from(item)!)!,
  );
}

List<T>? _readList<T>(dynamic json, T Function(Map<String, dynamic>) read) {
  if (json == null) return null;
  return [for (final item in json as List) read(item as Map<String, dynamic>)];
}

Future<DayCopy?> savedDayCopy() async {
  final saved = await Store.dayCopy();
  if (saved == null) return null;
  return DayCopy.fromJson(jsonDecode(saved) as Map<String, dynamic>);
}

Future<void> forgetDayCopy() => Store.alone(() => Store.setDayCopy(null));

/// Saves the coming days again, when offline Kevin is on and the copy is not
/// new. Without a connection the old copy stays.
Future<void> refreshDayCopy(Api api) async {
  try {
    if (!await _isWanted(api) || await _isFresh()) return;
    final copy = await _getDays(api, DateTime.now());
    await Store.alone(() async {
      // A sign-out or "off" while the servers answered wins.
      if (await _isWanted(api)) await Store.setDayCopy(jsonEncode(copy));
    });
  } catch (_) {
    // Away from home, or a server is busy: the next check tries again.
  }
}

/// The background check can't ask about the model, so there an older copy
/// shows that offline Kevin is on. Turning him off deletes it.
Future<bool> _isWanted(Api api) async {
  if (!api.hasLogin || !await isSignedIn()) return false;
  if (await Store.dayCopy() != null) return true;
  return (await OfflineModel.status()).state == OfflineModelState.ready;
}

Future<bool> _isFresh() async {
  final copy = await savedDayCopy();
  if (copy == null) return false;
  // The phone's clock can have been set back.
  return DateTime.now().difference(copy.savedAt).abs() < _freshFor;
}

Future<DayCopy> _getDays(Api api, DateTime now) async {
  final servers = await api.serverList();
  if (servers is! Map) throw ApiError(502, 'The server sent no list.');
  final hasCalendar = listedAddress(servers, 'calendar') != null;
  final hasTasks = listedAddress(servers, 'tasks') != null;
  return DayCopy(
    savedAt: now,
    events: hasCalendar
        ? await _orNotAllowed(getEvents(api, now, _daysToSave))
        : null,
    tasks: hasTasks ? await _orNotAllowed(getTasks(api)) : null,
    reminders: await api.reminders(),
  );
}

/// Null when this account may not use that app.
Future<T?> _orNotAllowed<T>(Future<T> answer) async {
  try {
    return await answer;
  } on ApiError catch (problem) {
    if (problem.status == 403) return null;
    rethrow;
  }
}

/// The events of [dayCount] days in Kevin Calendar, from the day of [now] on.
Future<List<DayEvent>> getEvents(Api api, DateTime now, int dayCount) async {
  final endDay = DateTime(now.year, now.month, now.day + dayCount);
  final answer = await api.calendar(
    'GET',
    '/v1/instances?from=${dateText(now)}&to=${dateText(endDay)}',
  );
  final events = <DayEvent>[];
  for (final item in (answer as Map)['instances'] as List) {
    if (item['status'] == 'cancelled') continue;
    events.add(DayEvent.fromJson(item as Map<String, dynamic>));
  }
  return events;
}

/// Every open task in Kevin Tasks.
Future<List<DayTask>> getTasks(Api api) async {
  // Without a cursor the answer has every open task.
  final answer = await api.tasks('GET', '/v1/sync');
  final tasks = <DayTask>[];
  for (final item in (answer as Map)['tasks'] as List) {
    if (item['completed_at'] != null) continue;
    tasks.add(DayTask.fromJson(item as Map<String, dynamic>));
  }
  return tasks;
}
