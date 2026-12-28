// Finds the event that Kevin should move or delete, and changes it in Kevin
// Calendar with this person's own login.
import 'dart:async';
import 'dart:io';

import 'api.dart';
import 'proposal.dart';
import 'proposal_actions.dart';

const _changeItThere = 'Change this one in Kevin Calendar.';

/// Why an event cannot be changed, in words for the person.
class CannotChange implements Exception {
  const CannotChange(this.why);
  final String why;
}

/// One event of the search. Its times are the phone's clock times.
class FoundEvent {
  const FoundEvent(this.id, this.title, this.times);
  final String id;
  final String title;

  /// "start", "end" and "all_day", as [eventTime] reads them.
  final Map<String, dynamic> times;
}

/// Exactly what will change. The errand server keeps it with the proposal, so
/// a second try does the same again, and Undo knows the old times.
class EventChange {
  const EventChange({
    required this.eventId,
    required this.title,
    required this.calendar,
    required this.isOnlyMine,
    required this.revision,
    required this.before,
    required this.after,
  });
  final String eventId;
  final String title;
  final String calendar;
  final bool isOnlyMine;
  final int revision;

  /// "start", "end" and "all_day" as Kevin Calendar has them.
  final Map<String, dynamic> before;

  /// The same after a move. Null for a delete.
  final Map<String, dynamic>? after;

  Map<String, dynamic> toJson() => {
    'event_id': eventId,
    'title': title,
    'calendar': calendar,
    'only_mine': isOnlyMine,
    'revision': revision,
    'before': before,
    'after': after,
  };

  /// Null when the proposal's result holds none.
  static EventChange? from(Map<String, dynamic> result) {
    final json = result['change'];
    if (json is! Map<String, dynamic>) return null;
    return EventChange(
      eventId: json['event_id'] as String,
      title: json['title'] as String,
      calendar: json['calendar'] as String,
      isOnlyMine: json['only_mine'] as bool,
      revision: json['revision'] as int,
      before: json['before'] as Map<String, dynamic>,
      after: json['after'] as Map<String, dynamic>?,
    );
  }
}

/// What the search gave: a change, or why there is none.
class EventLookup {
  const EventLookup({this.choices = const [], this.change, this.problem});

  /// The events that fit, when there are more than one.
  final List<FoundEvent> choices;
  final EventChange? change;
  final String? problem;
}

/// Looks for the event of [proposal]. [pickedId] is the one that the person
/// tapped in a list of several.
Future<EventLookup> lookUpEvent(
  Api api,
  Proposal proposal, {
  String? pickedId,
}) async {
  try {
    if (pickedId != null) {
      return EventLookup(change: await _planChange(api, proposal, pickedId));
    }
    final found = await _findEvents(api, proposal);
    if (found.isEmpty) throw const CannotChange("I can't find that event.");
    if (found.length > 1) return EventLookup(choices: found);
    return EventLookup(
      change: await _planChange(api, proposal, found.first.id),
    );
  } on CannotChange catch (problem) {
    return EventLookup(problem: problem.why);
  }
}

/// The events whose own title has every word that was said.
Future<List<FoundEvent>> _findEvents(Api api, Proposal proposal) async {
  final title = proposal.content['title'] as String;
  final day = proposal.content['day'] as String?;
  final query = {'q': title, 'from': day ?? _today()};
  if (day != null) query['to'] = dayAfter(day);
  final address = Uri(path: '/v1/search', queryParameters: query);
  final answer = await api.calendar('GET', '$address');
  if (answer is! Map) throw ApiError(502, 'The calendar sent no events.');

  final foundById = <String, FoundEvent>{};
  for (final item in [...?answer['upcoming'], ...?answer['earlier']]) {
    // The search looks in descriptions too, and that could be a wrong event.
    if (!hasEveryWord('${item['title']}', title)) continue;
    // A repeating event is there twice.
    final id = item['event_id'] as String;
    foundById.putIfAbsent(id, () => _foundEvent(id, item));
  }
  return foundById.values.toList();
}

String _today() => DateTime.now().toIso8601String().substring(0, 10);

/// True when each word of [wanted] begins a word of [title].
bool hasEveryWord(String title, String wanted) {
  final titleWords = _words(title);
  for (final word in _words(wanted)) {
    if (!titleWords.any((titleWord) => titleWord.startsWith(word))) {
      return false;
    }
  }
  return true;
}

List<String> _words(String text) {
  final words = text.toLowerCase().split(
    RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true),
  );
  return words.where((word) => word.isNotEmpty).toList();
}

FoundEvent _foundEvent(String id, dynamic item) {
  final isAllDay = item['all_day'] == true;
  final start = item['start'] as String, end = item['end'] as String;
  return FoundEvent(id, '${item['title']}', {
    'all_day': isAllDay,
    'start': isAllDay ? start : _phoneClock(start),
    'end': isAllDay ? end : _phoneClock(end),
  });
}

/// "2027-01-05T21:00:00Z" as this phone's clock shows it.
String _phoneClock(String utcTime) =>
    DateTime.parse(utcTime).toLocal().toIso8601String().substring(0, 16);

/// Reads the event in full and works out what will be different.
Future<EventChange> _planChange(
  Api api,
  Proposal proposal,
  String eventId,
) async {
  final event = await api.calendar('GET', '/v1/events/$eventId');
  if (event is! Map) throw ApiError(502, 'The calendar sent no event.');
  final isRepeating = event['rrule'] != null || event['series_id'] != null;
  if (isRepeating || event['details_hidden'] == true) {
    throw const CannotChange(_changeItThere);
  }
  final before = {
    'all_day': event['all_day'],
    'start': event['start'],
    'end': event['end'],
  };
  Map<String, dynamic>? after;
  if (proposal.kind == 'event_move') {
    await _checkNewTime(api, proposal, event);
    after = movedTimes(before, proposal.content);
  }
  final calendar = await _calendarOf(api, '${event['calendar_id']}');
  return EventChange(
    eventId: eventId,
    title: '${event['title']}',
    calendar: '${calendar['name']}',
    isOnlyMine: isOnlyMine(calendar, await readShares(api, calendar)),
    revision: event['revision'] as int,
    before: before,
    after: after,
  );
}

/// A new clock time is in the person's own zone, so it fits only such events.
Future<void> _checkNewTime(Api api, Proposal proposal, Map event) async {
  if (proposal.content['new_time'] == null) return;
  if (event['all_day'] == true) throw const CannotChange(_changeItThere);
  final settings = await api.calendar('GET', '/v1/settings');
  if (settings is! Map || settings['time_zone'] != event['time_zone']) {
    throw const CannotChange(_changeItThere);
  }
}

Future<Map<String, dynamic>> _calendarOf(Api api, String calendarId) async {
  final list = await api.calendar('GET', '/v1/calendars');
  for (final calendar in (list is Map ? list['calendars'] as List : const [])) {
    if (calendar['id'] == calendarId) return calendar;
  }
  throw const CannotChange(_changeItThere);
}

/// The times after a move. What was not said stays, and so does the length.
Map<String, dynamic> movedTimes(
  Map<String, dynamic> before,
  Map<String, dynamic> content,
) {
  final start = before['start'] as String, end = before['end'] as String;
  final newDay = content['new_day'] as String? ?? start.substring(0, 10);
  final String newStart, newEnd;
  if (before['all_day'] == true) {
    newStart = newDay;
    final minutes = _minutesBetween('${start}T00:00', '${newDay}T00:00');
    newEnd = minutesLater('${end}T00:00', minutes).substring(0, 10);
  } else {
    final newTime = content['new_time'] as String? ?? start.substring(11, 16);
    newStart = '${newDay}T$newTime';
    newEnd = minutesLater(end, _minutesBetween(start, newStart));
  }
  if (newStart == start) {
    throw const CannotChange('It is at that time already.');
  }
  return {'all_day': before['all_day'], 'start': newStart, 'end': newEnd};
}

/// Counted in UTC, so the phone's own clock change does not matter.
int _minutesBetween(String from, String to) =>
    DateTime.parse('${to}Z').difference(DateTime.parse('${from}Z')).inMinutes;

/// Moves or deletes the event. The errand server says yes to one phone only.
Future<void> changeEvent(Api api, Proposal proposal, EventChange change) async {
  final kept = {'change': change.toJson()};
  await api.moveProposal(proposal.id, 'doing', result: kept);
  proposalChanges.value++;
  final dynamic answer;
  try {
    answer = await _sendChange(api, proposal, change);
  } on ApiError catch (problem) {
    final why = problem.status == 409
        ? 'This event was changed. Look at it first.'
        : problem.message;
    return failProposal(api, proposal, {'why': why});
  } on IOException {
    return failProposal(api, proposal, {'why': noAnswer, ...kept});
  } on TimeoutException {
    return failProposal(api, proposal, {'why': noAnswer, ...kept});
  }
  final result = {...kept, 'revision': answer['revision']};
  await api.moveProposal(proposal.id, 'done', result: result);
  proposalChanges.value++;
}

Future<dynamic> _sendChange(Api api, Proposal proposal, EventChange change) {
  final after = change.after;
  if (after == null) {
    return api.calendar(
      'DELETE',
      '/v1/events/${change.eventId}',
      idempotencyKey: proposal.id,
    );
  }
  return _setTimes(api, proposal, change, after, change.revision);
}

Future<dynamic> _setTimes(
  Api api,
  Proposal proposal,
  EventChange change,
  Map<String, dynamic> times,
  int revision,
) => api.calendar(
  'PATCH',
  '/v1/events/${change.eventId}',
  body: {
    'base_revision': revision,
    'start': times['start'],
    'end': times['end'],
  },
  idempotencyKey: proposal.id,
);

/// Moves the event back, or brings it back.
Future<void> undoChange(Api api, Proposal proposal, EventChange change) async {
  if (change.after == null) {
    await api.calendar(
      'POST',
      '/v1/events/${change.eventId}/restore',
      idempotencyKey: proposal.id,
    );
  } else {
    final revision = proposal.result['revision'] as int;
    try {
      await _setTimes(api, proposal, change, change.before, revision);
    } on ApiError catch (problem) {
      if (problem.status != 409) rethrow;
      throw const CannotChange('This event was changed. Look at it first.');
    }
  }
  await api.moveProposal(proposal.id, 'undone');
  proposalChanges.value++;
}
