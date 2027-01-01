// The daily brief: this person's plans, tasks and reminders of today and
// tomorrow, straight from Kevin Calendar, Kevin Tasks and the errand server.
// No model writes it, so no time in it can be made up.
import 'api.dart';
import 'day_answer.dart';
import 'day_copy.dart';

/// Today and tomorrow.
const _dayCount = 2;

/// What can be in a brief.
enum BriefPart {
  calendar('your calendar'),
  tasks('your tasks'),
  reminders('your reminders');

  const BriefPart(this.words);
  final String words;
}

class Brief {
  const Brief({
    required this.madeAt,
    this.events = const [],
    this.tasks = const [],
    this.reminders = const [],
    this.unreachable = const [],
    this.hasAnyPart = true,
  });
  final DateTime madeAt;
  final List<DayEvent> events;
  final List<DayTask> tasks;
  final List<Reminder> reminders;

  /// The parts whose server did not answer. A part that this home does not
  /// have is not one of them.
  final List<BriefPart> unreachable;

  /// False when no server answered: then there is nothing to say of the day.
  final bool hasAnyPart;

  DateTime get today => DateTime(madeAt.year, madeAt.month, madeAt.day);
  DateTime get tomorrow => DateTime(today.year, today.month, today.day + 1);

  /// The plans of [day]: first the ones without a time, then by start.
  List<DayEvent> eventsOn(DateTime day) {
    final found = events.where((event) => isEventOn(event, day)).toList();
    found.sort((a, b) {
      if (a.isAllDay != b.isAllDay) return a.isAllDay ? -1 : 1;
      return a.start.compareTo(b.start);
    });
    return found;
  }

  /// What is still to do today. Late tasks come first.
  List<DayTask> get tasksForToday {
    final lastDay = dateText(today);
    return _sorted((day) => day.compareTo(lastDay) <= 0);
  }

  List<DayTask> get tasksForTomorrow {
    final wantedDay = dateText(tomorrow);
    return _sorted((day) => day == wantedDay);
  }

  List<DayTask> _sorted(bool Function(String day) isWanted) {
    final found = <DayTask>[];
    for (final task in tasks) {
      final day = task.day;
      if (day != null && isWanted(day)) found.add(task);
    }
    found.sort((a, b) => taskOrder(a).compareTo(taskOrder(b)));
    return found;
  }

  bool isLate(DayTask task) {
    final day = task.day;
    return day != null && day.compareTo(dateText(today)) < 0;
  }

  /// The reminders that still ring today.
  List<Reminder> get remindersLeftToday {
    final found = <Reminder>[];
    for (final reminder in reminders) {
      if (!reminder.at.isAfter(madeAt)) continue;
      if (reminder.at.isBefore(tomorrow)) found.add(reminder);
    }
    found.sort((a, b) => a.at.compareTo(b.at));
    return found;
  }

  /// The next plan of today that has a time and did not start yet.
  DayEvent? get nextEvent {
    for (final event in eventsOn(today)) {
      if (!event.isAllDay && event.start.isAfter(madeAt)) return event;
    }
    return null;
  }
}

/// Gets the brief for the day of [now]. A server that does not answer only
/// leaves out its own part. A lost login is the one error that is thrown.
Future<Brief> getBrief(Api api, DateTime now) async {
  final servers = await _serverListOrNull(api);
  final unreachable = <BriefPart>[];
  var hasAnyPart = false;
  var isSignedOut = false;

  Future<List<T>> read<T>(BriefPart part, Future<List<T>> answer) async {
    try {
      final items = await answer;
      hasAnyPart = true;
      return items;
    } on SignedOut {
      isSignedOut = true;
    } on ApiError catch (problem) {
      if (!_isNotForThisPerson(problem)) unreachable.add(part);
    } catch (_) {
      unreachable.add(part);
    }
    return [];
  }

  // Without the list nobody knows which apps this home has, so both are asked.
  final hasCalendar =
      servers == null || listedAddress(servers, 'calendar') != null;
  final hasTasks = servers == null || listedAddress(servers, 'tasks') != null;
  final (events, tasks, reminders) = await (
    hasCalendar
        ? read(BriefPart.calendar, getEvents(api, now, _dayCount))
        : Future.value(<DayEvent>[]),
    hasTasks ? read(BriefPart.tasks, getTasks(api)) : Future.value(<DayTask>[]),
    read(BriefPart.reminders, api.reminders()),
  ).wait;
  if (isSignedOut) throw SignedOut();
  unreachable.sort((a, b) => a.index.compareTo(b.index));
  return Brief(
    madeAt: now,
    events: events,
    tasks: tasks,
    reminders: reminders,
    unreachable: unreachable,
    hasAnyPart: hasAnyPart,
  );
}

/// True when the server answers, but has nothing for this account: it may not
/// use that app, or the server is too old to have it.
bool _isNotForThisPerson(ApiError problem) =>
    problem is NotForThisAccount ||
    problem.status == 403 ||
    problem.status == 404;

Future<Map<dynamic, dynamic>?> _serverListOrNull(Api api) async {
  try {
    final servers = await api.serverList();
    return servers is Map ? servers : null;
  } catch (_) {
    return null;
  }
}
