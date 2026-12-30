// "What's on tomorrow?" and "what are my tasks?" without a connection. Only
// plain questions are matched, like the timers in quick_clock.dart. Anything
// else goes to the model, which can't see the day.
import 'quick_clock.dart';

enum DayTopic { everything, events, tasks, reminders }

/// A question about the saved days.
class DayAsk {
  const DayAsk(this.topic, {this.firstDay, this.dayCount = 1});
  final DayTopic topic;

  /// Null when the question names no day.
  final DateTime? firstDay;
  final int dayCount;
}

const _weekdays = [
  'monday',
  'tuesday',
  'wednesday',
  'thursday',
  'friday',
  'saturday',
  'sunday',
];

const _day =
    r'(?<day>today|tonight|tomorrow|this weekend|this week|next week|'
    r'(?:this )?(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday))'
    r'(?: morning| afternoon| evening| night)?';

/// "What's on tomorrow". Not "what is today", which asks for the date.
final _onAsk = RegExp(
  '^(?:whats|what is)(?: on| planned| scheduled)+(?: for| on)? $_day\$',
);

/// "What do I have tomorrow", "am I free on Friday".
final _haveAsk = RegExp(
  '^(?:what do i have|what have i got|what do i need|do i have anything|'
  'have i got anything|is there anything|anything|am i free|am i busy)'
  '(?: on| planned| scheduled| to do)*(?: for| on)? $_day\$',
);

/// "How does my day look", "what does tomorrow look like".
final _lookAsk = RegExp(
  '^(?:how does|what does|whats) (?:my (?:day|week)|$_day)'
  ' look(?:ing)?(?: like)?\$',
);

/// "How is my day".
final _howAsk = RegExp('^(?:how is|hows) my (?:day|week)(?: looking)?\$');

/// "What's on my calendar this week", "do I have any tasks today".
final _topicAsk = RegExp(
  '^(?:(?:whats|what is|what are|what|show me|show|list|read|check|do i have|'
  'have i got|are there|when is|whens) )?(?:on |in )?(?:any |all )?'
  '(?:my |the )?(?:next |open |upcoming )?(?:(?<dayBefore>today|tomorrow)s )?'
  '(?<topic>calendar|schedule|agenda|events?|appointments?|meetings?|'
  'tasks?|to ?dos?|to ?do list|task list|reminders?)'
  '(?: do i have| have i got| are there)?(?: planned| scheduled| due| set)?'
  '(?:(?: for| on)? $_day)?\$',
);

/// What [text] asks about the coming days, or null for anything else.
DayAsk? readDayAsk(String text, DateTime now) {
  final ask = plainWords(text);
  final topicMatch = _topicAsk.firstMatch(ask);
  if (topicMatch != null) {
    final dayWords =
        topicMatch.namedGroup('day') ?? topicMatch.namedGroup('dayBefore');
    return _dayAsk(_topicOf(topicMatch.namedGroup('topic')!), dayWords, now);
  }
  final defaultDay = ask.contains('my week') ? 'this week' : 'today';
  if (_howAsk.hasMatch(ask)) {
    return _dayAsk(DayTopic.everything, defaultDay, now);
  }
  for (final pattern in [_onAsk, _haveAsk, _lookAsk]) {
    final match = pattern.firstMatch(ask);
    if (match == null) continue;
    final dayWords = match.namedGroup('day') ?? defaultDay;
    return _dayAsk(DayTopic.everything, dayWords, now);
  }
  return null;
}

DayTopic _topicOf(String word) {
  if (word.startsWith('reminder')) return DayTopic.reminders;
  if (word.startsWith('t')) return DayTopic.tasks;
  return DayTopic.events;
}

DayAsk _dayAsk(DayTopic topic, String? dayWords, DateTime now) {
  DayAsk days(int daysFromNow, int dayCount) => DayAsk(
    topic,
    firstDay: DateTime(now.year, now.month, now.day + daysFromNow),
    dayCount: dayCount,
  );
  final daysToMonday = 8 - now.weekday;
  switch (dayWords) {
    case null:
      return DayAsk(topic);
    case 'today' || 'tonight':
      return days(0, 1);
    case 'tomorrow':
      return days(1, 1);
    case 'this week':
      return days(0, 7);
    case 'next week':
      return days(daysToMonday, 7);
    case 'this weekend':
      final isSunday = now.weekday == DateTime.sunday;
      return isSunday ? days(0, 1) : days(DateTime.saturday - now.weekday, 2);
  }
  final weekday = _weekdays.indexOf(dayWords.split(' ').last) + 1;
  return days((weekday - now.weekday) % 7, 1);
}
