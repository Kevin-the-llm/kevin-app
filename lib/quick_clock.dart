// "Set a timer for 5 minutes" and "wake me up at 6:30" without a connection.
// The same rules as the server's quick_clock.py and clock.py, so the same
// sentences work at home and offline. Change both together.
import 'dart:convert';

import 'api.dart';

const _numberWords = {
  'a': 1,
  'an': 1,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'thirteen': 13,
  'fourteen': 14,
  'fifteen': 15,
  'sixteen': 16,
  'seventeen': 17,
  'eighteen': 18,
  'nineteen': 19,
};

const _tensWords = {
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'fifty': 50,
  'sixty': 60,
  'ninety': 90,
};

/// By the first letter of the unit.
const _unitSeconds = {'h': 3600, 'm': 60, 's': 1};

/// Android's own limit for a timer.
const _longestTimer = 24 * 60 * 60;
const _longestLabel = 40;
const _longestAsk = 120;

final _filler = RegExp(
  r'^(?:(?:hey|hi|ok|okay)\s+)?(?:kevin\s+)?'
  r'(?:(?:can|could|would|will) you\s+)?(?:please\s+)?',
);
final _politeEnd = RegExp(r' (?:please|kevin|thanks|thank you)$');

final _durationPart = RegExp(
  r'(\d+|[a-z]+(?: [a-z]+)?) ((?:hour|hr|minute|min|second|sec)s?)'
  r'(?: and a half)?',
);

const _label =
    r'(?: (?:for|called|named) (?:the )?(?<label>[a-z]+(?: [a-z]+){0,2}))?';
final _timerPatterns = [
  RegExp(
    r'^(?:set|start|make)?(?: a| an)? ?timer (?:for )?(?<length>.+?)'
    '$_label\$',
  ),
  RegExp(
    r'^(?:set|start|make)?(?: a| an)? ?(?<length>.+?) timer'
    '$_label\$',
  ),
];

const _time =
    r'(?<hour>\d{1,2})(?:[: ](?<minute>\d{2}))?(?: ?(?<half>am|pm))?'
    r'(?: oclock)?'
    r'(?: (?<dayPart>in the morning|in the afternoon|in the evening|tonight|'
    r'at night))?$';
final _alarmPattern = RegExp(
  '^(?:set|make)?(?: an| the| my)? ?alarm (?:for|at) $_time',
);
final _wakePattern = RegExp('^wake me(?: up)? at $_time');
final _wholeTime = RegExp('^$_time');

/// The answer to a plain timer or alarm ask, with the clock app's step in it.
/// Null for anything else, and for any doubt.
QuickAnswer? quickClock(String text) {
  final ask = plainWords(text);
  if (ask.isEmpty || ask.length > _longestAsk) return null;
  return _timer(ask) ?? _alarm(ask);
}

/// Lower case, "6.30 p.m." as "6:30 pm", no other signs, no "hey Kevin".
String plainWords(String text) {
  final plain = text
      .toLowerCase()
      .replaceAllMapped(RegExp(r'\b([ap])\.\s?m\.?'), (m) => '${m[1]}m')
      .replaceAllMapped(RegExp(r'(\d)\.(\d\d)\b'), (m) => '${m[1]}:${m[2]}')
      // Phone keyboards write a curly apostrophe.
      .replaceAll(RegExp("['’]"), '')
      .replaceAll(RegExp('[^a-z0-9: ]+'), ' ')
      .replaceAll(RegExp(' +'), ' ')
      .trim();
  return withoutPoliteWords(plain);
}

/// [plain] without "hey kevin can you please" in front and "thanks" behind.
String withoutPoliteWords(String plain) =>
    plain.replaceFirst(_filler, '').replaceFirst(_politeEnd, '').trim();

/// 7, "seven" or "twenty five" as a number, or null.
int? wordsAsNumber(String text) {
  final number = int.tryParse(text) ?? _numberWords[text] ?? _tensWords[text];
  if (number != null) return number;
  final words = text.split(' ');
  if (words.length != 2 || words[1] == 'a' || words[1] == 'an') return null;
  final tens = _tensWords[words[0]];
  final ones = _numberWords[words[1]];
  if (tens == null || ones == null || ones > 9) return null;
  return tens + ones;
}

/// The seconds in "5 minutes", "an hour and 30 minutes" or "half an hour".
/// Null when any word is not part of a length.
int? _seconds(String text) {
  if (text == 'half an hour' || text == 'a half hour' || text == 'half hour') {
    return 1800;
  }
  var total = 0;
  var position = 0;
  for (final part in _durationPart.allMatches(text)) {
    final between = text.substring(position, part.start).trim();
    if (between.isNotEmpty && between != 'and') return null;
    final amount = wordsAsNumber(part[1]!);
    if (amount == null) return null;
    final unit = _unitSeconds[part[2]![0]]!;
    total += amount * unit;
    if (part[0]!.endsWith('and a half')) total += unit ~/ 2;
    position = part.end;
  }
  if (position != text.length) return null;
  return total;
}

QuickAnswer? _timer(String ask) {
  for (final pattern in _timerPatterns) {
    final match = pattern.firstMatch(ask);
    if (match == null) continue;
    final seconds = _seconds(match.namedGroup('length')!);
    if (seconds == null || seconds < 1) continue;
    if (seconds > _longestTimer) return null;
    final label = _shortLabel(match.namedGroup('label'));
    return _answer({
      'do': 'timer',
      'seconds': seconds,
      'label': label,
    }, 'a timer of ${_lengthInWords(seconds)}');
  }
  return null;
}

String _shortLabel(String? label) {
  if (label == null) return '';
  if (label.length <= _longestLabel) return label;
  return label.substring(0, _longestLabel).trim();
}

/// "1 hour 30 minutes".
String _lengthInWords(int seconds) {
  final counts = {
    'hour': seconds ~/ 3600,
    'minute': seconds % 3600 ~/ 60,
    'second': seconds % 60,
  };
  final parts = <String>[];
  for (final MapEntry(key: unit, value: count) in counts.entries) {
    if (count == 1) parts.add('1 $unit');
    if (count > 1) parts.add('$count ${unit}s');
  }
  return parts.join(' ');
}

QuickAnswer? _alarm(String ask) {
  final wakeMatch = _wakePattern.firstMatch(ask);
  final match = wakeMatch ?? _alarmPattern.firstMatch(ask);
  if (match == null) return null;
  final hour = _alarmHour(match, isWakeUp: wakeMatch != null);
  final minute = int.parse(match.namedGroup('minute') ?? '0');
  if (hour == null || minute > 59) return null;
  return _answer({
    'do': 'alarm',
    'hour': hour,
    'minute': minute,
    'label': '',
  }, 'an alarm for ${timeInWords(hour, minute)}');
}

/// The hour on a 24-hour clock, or null when am or pm is unclear.
int? _alarmHour(RegExpMatch match, {required bool isWakeUp}) {
  final hourText = match.namedGroup('hour')!;
  final hour = int.parse(hourText);
  final dayPart = match.namedGroup('dayPart');
  var half = match.namedGroup('half');
  final isNight = dayPart == 'tonight' || dayPart == 'at night';
  if (isNight && half == null) {
    // "12 tonight" is midnight, and "2 at night" could be 2 am or 2 pm.
    if (hour == 12) return 0;
    if (hour < 5) return null;
  }
  if (dayPart == 'in the morning') {
    half ??= 'am';
  } else if (dayPart != null) {
    half ??= 'pm';
  }
  if (half != null) {
    if (hour < 1 || hour > 12) return null;
    return half == 'pm' ? hour % 12 + 12 : hour % 12;
  }
  if (hour > 23) return null;
  if (hour > 12 || hourText.startsWith('0')) return hour;
  return isWakeUp ? hour % 12 : null;
}

/// "7:30 pm" or "7 in the morning" on a 24-hour clock. Null when it is no
/// time, or am or pm is unclear.
({int hour, int minute})? timeOfDay(String text) {
  final match = _wholeTime.firstMatch(text);
  if (match == null) return null;
  final hour = _alarmHour(match, isWakeUp: false);
  final minute = int.parse(match.namedGroup('minute') ?? '0');
  if (hour == null || minute > 59) return null;
  return (hour: hour, minute: minute);
}

/// "7:05 am".
String timeInWords(int hour, int minute) {
  final shownHour = hour % 12 == 0 ? 12 : hour % 12;
  final shownMinute = '$minute'.padLeft(2, '0');
  return '$shownHour:$shownMinute ${hour < 12 ? 'am' : 'pm'}';
}

QuickAnswer _answer(Map<String, Object> step, String what) {
  final label = step['label'] == '' ? '' : ' (${step['label']})';
  return QuickAnswer(
    'The clock app on this phone now has $what$label.',
    'clock',
    form: jsonEncode({'device': 'clock', ...step}),
  );
}
