// "Cancel my 7 am alarm", "turn on the flashlight" and "set the screen
// brightness to 50%" without a connection. The same rules as the server's
// quick_phone.py, clock.py and phone.py, so the same sentences work at home
// and offline. Change them together.
import 'dart:convert';

import 'api.dart';
import 'quick_clock.dart';

const _longestAsk = 120;

/// "Turn off the alarm" can mean the alarm system of the house, so those
/// verbs need "my".
const _cancel =
    '(?:(?:cancel|delete|remove) (?:my |the )?|'
    '(?:turn off|switch off|stop) my )';
final _cancelOnlyAlarm = RegExp('^${_cancel}alarm\$');
final _cancelNextAlarm = RegExp('^${_cancel}next alarm\$');
final _cancelAllAlarms = RegExp(
  r'^(?:cancel|delete|remove|turn off|switch off|stop) (?:all )?(?:of )?'
  r'my alarms$'
  r'|^(?:cancel|delete|remove) all (?:the )?alarms$',
);
final _cancelAlarmAt = [
  RegExp('^$_cancel(?<time>.+) alarm\$'),
  RegExp('^${_cancel}alarm (?:for|at) (?<time>.+)\$'),
];
final _changeAlarm = [
  RegExp(r'^(?:change|move) (?:my|the) (?<old>.+) alarm to (?<new>.+)$'),
  RegExp(
    r'^(?:change|move) (?:my|the) alarm (?:from|for|at) (?<old>.+) '
    r'to (?<new>.+)$',
  ),
];
final _cancelTimer = RegExp(
  r'^(?:cancel|delete|remove|stop|end|turn off) (?:all )?(?:my |the )?'
  r'timers?$',
);

const _flashlight = '(?:the |my )?(?:flashlight|torch)';
const _doNotDisturb = '(?:the |my )?(?:do not disturb|dnd)(?: mode)?';

const _screen = '(?:the |my )?(?:screen|phone|phones|phone screen)';
final _setBrightness = RegExp(
  '^(?:(?:set|change|put|turn) )?$_screen brightness (?:to |at )?'
  r'(?<level>[a-z0-9 ]+?)(?: percent)?$',
);
final _brighter = RegExp(
  '^(?:make $_screen brighter|brighten $_screen|'
  '(?:turn up|increase|raise) $_screen brightness)\$',
);
final _dimmer = RegExp(
  '^(?:make $_screen (?:dimmer|darker)|dim $_screen|'
  '(?:turn down|decrease|lower|reduce) $_screen brightness)\$',
);
const _brightnessWords = {
  'max': 100,
  'maximum': 100,
  'full': 100,
  'min': 0,
  'minimum': 0,
};

/// The answer to a plain ask to cancel or move an alarm, to stop a timer, or
/// to change a setting of the phone, with the phone's step in it. Null for
/// anything else, and for any doubt.
QuickAnswer? quickPhone(String text) {
  final ask = plainWords(text);
  if (ask.isEmpty || ask.length > _longestAsk) return null;
  return _alarmToCancel(ask) ??
      _alarmToChange(ask) ??
      _timerToCancel(ask) ??
      _switch(ask, _flashlight, 'flashlight', 'The flashlight') ??
      _switch(ask, _doNotDisturb, 'do_not_disturb', 'Do Not Disturb') ??
      _brightness(ask);
}

QuickAnswer? _alarmToCancel(String ask) {
  if (_cancelOnlyAlarm.hasMatch(ask)) {
    return _cancelWhich(
      'only',
      'your alarm. If you have more than one, pick it there',
    );
  }
  if (_cancelNextAlarm.hasMatch(ask)) {
    return _cancelWhich('next', 'your next alarm');
  }
  if (_cancelAllAlarms.hasMatch(ask)) {
    return _cancelWhich('all', 'all your alarms');
  }
  for (final pattern in _cancelAlarmAt) {
    final match = pattern.firstMatch(ask);
    if (match == null) continue;
    final time = timeOfDay(match.namedGroup('time')!);
    if (time == null) continue;
    final timeWords = timeInWords(time.hour, time.minute);
    return _cancelWhich(
      'time',
      'your $timeWords alarm',
      time: {'hour': time.hour, 'minute': time.minute},
    );
  }
  return null;
}

QuickAnswer _cancelWhich(
  String which,
  String what, {
  Map<String, Object> time = const {},
}) => _answer('clock', {
  'do': 'cancel_alarm',
  'which': which,
  ...time,
}, 'I opened the clock app and asked it to cancel $what.');

QuickAnswer? _alarmToChange(String ask) {
  for (final pattern in _changeAlarm) {
    final match = pattern.firstMatch(ask);
    if (match == null) continue;
    final oldTime = timeOfDay(match.namedGroup('old')!);
    final newTime = timeOfDay(match.namedGroup('new')!);
    if (oldTime == null || newTime == null || oldTime == newTime) continue;
    final oldWords = timeInWords(oldTime.hour, oldTime.minute);
    final newWords = timeInWords(newTime.hour, newTime.minute);
    return _answer(
      'clock',
      {
        'do': 'change_alarm',
        'old_hour': oldTime.hour,
        'old_minute': oldTime.minute,
        'hour': newTime.hour,
        'minute': newTime.minute,
      },
      'I set an alarm for $newWords, and asked the clock app to cancel the '
          'one for $oldWords.',
    );
  }
  return null;
}

QuickAnswer? _timerToCancel(String ask) {
  if (!_cancelTimer.hasMatch(ask)) return null;
  return _answer(
    'clock',
    {'do': 'cancel_timer'},
    "I asked the clock app to stop a timer that rings. I can't stop one that "
        'is still running, so I opened your timers for that.',
  );
}

/// [name] is how people call the thing that [setting] turns on and off.
QuickAnswer? _switch(
  String ask,
  String name,
  String setting,
  String shownName,
) {
  for (final (value, verb) in const [('on', 'enable'), ('off', 'disable')]) {
    final pattern = RegExp(
      '^(?:(?:turn|switch) $value $name|(?:(?:turn|switch) )?$name $value|'
      '$verb $name)\$',
    );
    if (pattern.hasMatch(ask)) {
      return _setting(setting, value, '$shownName is $value.');
    }
  }
  return null;
}

QuickAnswer? _brightness(String ask) {
  if (_brighter.hasMatch(ask)) {
    return _setting('brightness', 'up', 'I made the screen brighter.');
  }
  if (_dimmer.hasMatch(ask)) {
    return _setting('brightness', 'down', 'I made the screen dimmer.');
  }
  final level = _setBrightness.firstMatch(ask)?.namedGroup('level');
  if (level == null) return null;
  final percent = _brightnessWords[level] ?? wordsAsNumber(level);
  if (percent == null || percent > 100) return null;
  return _setting(
    'brightness',
    '$percent',
    'The screen brightness is $percent%.',
  );
}

QuickAnswer _setting(String setting, String value, String words) =>
    _answer('phone', {'do': setting, 'value': value}, words);

QuickAnswer _answer(String device, Map<String, Object> step, String words) =>
    QuickAnswer(words, device, form: jsonEncode({'device': device, ...step}));
