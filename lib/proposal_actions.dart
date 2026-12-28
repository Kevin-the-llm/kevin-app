// Does what Kevin proposed, in Kevin Calendar, with this person's own login.
import 'dart:async';
import 'dart:io';

import 'api.dart';
import 'music.dart';
import 'proposal.dart';

/// Where a new event goes, and whether other people would see it.
class TargetCalendar {
  const TargetCalendar({
    required this.id,
    required this.name,
    required this.timeZone,
    required this.eventMinutes,
    required this.isOnlyMine,
  });
  final String id;
  final String name;
  final String timeZone;
  final int eventMinutes;
  final bool isOnlyMine;
}

const _rolesThatWrite = {'owner', 'manage', 'write'};

/// The first calendar this person may write in, like Kevin Calendar picks it.
/// A shown one goes before a hidden one.
Map<String, dynamic>? pickCalendar(List<dynamic> calendars) {
  Map<String, dynamic>? hidden;
  for (final calendar in calendars) {
    if (calendar is! Map<String, dynamic>) continue;
    if (calendar['kind'] == 'subscription') continue;
    if (!_rolesThatWrite.contains(calendar['role'])) continue;
    if (calendar['shown'] == true) return calendar;
    hidden ??= calendar;
  }
  return hidden;
}

/// True when only the owner has it: nobody else sees a change.
bool isOnlyMine(Map<String, dynamic> calendar, dynamic shares) {
  if (calendar['role'] != 'owner' || shares is! Map) return false;
  final people = shares['shares'];
  return shares['everyone'] == null && people is List && people.length == 1;
}

Future<TargetCalendar> findTargetCalendar(Api api) async {
  final list = await api.calendar('GET', '/v1/calendars');
  final calendars = list is Map ? list['calendars'] : null;
  final calendar = pickCalendar(calendars is List ? calendars : const []);
  if (calendar == null) {
    throw ApiError(404, 'You have no calendar to add to.');
  }
  final settings = await api.calendar('GET', '/v1/settings');
  if (settings is! Map) throw ApiError(502, 'The calendar sent no settings.');
  final id = calendar['id'] as String;
  dynamic shares;
  if (calendar['role'] == 'owner') {
    shares = await api.calendar('GET', '/v1/calendars/$id/shares');
  }
  return TargetCalendar(
    id: id,
    name: '${calendar['name']}',
    timeZone: '${settings['time_zone']}',
    eventMinutes: settings['event_length_minutes'] as int,
    isOnlyMine: isOnlyMine(calendar, shares),
  );
}

/// A clock time some minutes later: "2027-01-05T23:30" + 60 is the next day.
/// Counted in UTC, so the phone's own clock change does not matter.
String minutesLater(String clockTime, int minutes) {
  final later = DateTime.parse('${clockTime}Z').add(Duration(minutes: minutes));
  return later.toIso8601String().substring(0, 16);
}

/// "2026-12-31" is "2027-01-01".
String dayAfter(String day) =>
    minutesLater('${day}T00:00', 24 * 60).substring(0, 10);

/// What POST /v1/events gets. The proposal's id is the event's id, so sending
/// it twice makes one event.
Map<String, dynamic> newEventBody(Proposal proposal, TargetCalendar calendar) {
  final content = proposal.content;
  final start = content['start'] as String;
  final end = content['end'] as String?;
  final body = <String, dynamic>{
    'id': proposal.id,
    'calendar_id': calendar.id,
    'title': content['title'],
    'location': content['location'],
    'all_day': content['all_day'],
    'start': start,
  };
  if (content['all_day'] == true) {
    // Kevin Calendar ends a whole day on the day after it.
    body['end'] = dayAfter(end ?? start);
  } else {
    body['end'] = end ?? minutesLater(start, calendar.eventMinutes);
    body['time_zone'] = calendar.timeZone;
  }
  return body;
}

/// Adds the event. The errand server says yes to one phone only.
Future<void> addEvent(
  Api api,
  Proposal proposal,
  TargetCalendar calendar,
) async {
  // Built first: words that make no event must not claim the proposal.
  final body = newEventBody(proposal, calendar);
  await api.moveProposal(proposal.id, 'doing');
  proposalChanges.value++;
  try {
    await api.calendar(
      'POST',
      '/v1/events',
      body: body,
      idempotencyKey: proposal.id,
    );
  } on ApiError catch (problem) {
    return _failed(api, proposal, problem.message);
  } on IOException {
    return _failed(api, proposal, _noAnswer);
  } on TimeoutException {
    return _failed(api, proposal, _noAnswer);
  }
  final result = {'event_id': proposal.id, 'calendar': calendar.name};
  await api.moveProposal(proposal.id, 'done', result: result);
  proposalChanges.value++;
}

/// The event may have arrived. Another try cannot add it twice.
const _noAnswer =
    'Your calendar did not answer. Try again, or look if it is there.';

Future<void> _failed(Api api, Proposal proposal, String why) async {
  await api.moveProposal(proposal.id, 'failed', result: {'why': why});
  proposalChanges.value++;
}

/// Takes back an event that Kevin added.
Future<void> undoAddEvent(Api api, Proposal proposal) async {
  await api.calendar('DELETE', '/v1/events/${proposal.result['event_id']}');
  await api.moveProposal(proposal.id, 'undone');
  proposalChanges.value++;
}

/// The proposals that [actAtOnce] still looks at.
final actingAtOnce = <String>{};

/// After a new answer: does at once what only this person will see. The rest
/// stays open, and its card asks. Never throws: the card shows the state.
Future<void> actAtOnce(Api api, List<String> ids) async {
  actingAtOnce.addAll(ids);
  for (final id in ids) {
    try {
      final proposal = await api.proposal(id);
      if (proposal.kind != 'event_add' || proposal.state != 'open') continue;
      final calendar = await findTargetCalendar(api);
      if (!calendar.isOnlyMine || await phoneLocked()) continue;
      await addEvent(api, proposal, calendar);
    } catch (_) {
      // The card asks, or offers another try.
    } finally {
      actingAtOnce.remove(id);
      proposalChanges.value++;
    }
  }
}
