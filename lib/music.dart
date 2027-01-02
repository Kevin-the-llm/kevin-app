// Kevin plays music on this phone or tablet, in YouTube Music, starts
// directions in Kevin Maps or Google Maps (a "navigate" step, device "maps"),
// sets and cancels timers and alarms in the clock app (device "clock"), and
// changes the flashlight, Do Not Disturb and the brightness, and calls a
// contact (device "phone").
//
// The home server plays nothing. When a person asks for music, Kevin calls
// a music tool on the server. The tool checks the request and answers with a
// fixed form on its first line, for example
//   {"device": "music", "do": "play", "search": "calm piano"}
// The app reads that form in Kevin's answer and tells YouTube Music on this
// device what to do. Only the form is read, never Kevin's words, and only for
// an answer that came in just now: an old chat never starts music again.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'phone_numbers.dart';

/// What the form may ask for.
const musicActions = {
  'play',
  'pause',
  'resume',
  'next',
  'previous',
  'volume_up',
  'volume_down',
};

/// The clock steps after which the clock app is in front: it does not tell
/// Kevin what it found, so the person sees it there.
const _opensClock = {'cancel_alarm', 'change_alarm', 'cancel_timer'};

const _phoneSettings = {'flashlight', 'do_not_disturb', 'brightness'};

/// "call" starts a call to a number, "dial" opens the phone app with it. Both
/// come only from the app itself (call_ask.dart). "call_contact" is what the
/// chat model may ask for: it looks up a name, and the person starts the call.
const _calls = {'call', 'dial', 'call_contact'};

const _longestName = 80;

const contactsRefused =
    "I can't see your contacts yet. Allow Contacts for Kevin in your phone's "
    'settings, then ask me again.';

/// One thing for an app on this device (the music app, a maps app, the clock
/// app), or for a setting of the phone.
class MusicStep {
  const MusicStep(this.action, [this.search = '', this.mode = '']);
  final String action;

  /// What to look for ("play"), where to go ("navigate"), what a timer or an
  /// alarm is for, or the number or name to call. For "change_alarm": its old
  /// time.
  final String search;

  /// How to travel, for "navigate": driving, walking, bicycling, two-wheeler.
  /// For "timer": its seconds. For "alarm" and "change_alarm": its time, as
  /// "hour:minute". For "cancel_alarm": its time, or next, all or only. For a
  /// setting of the phone: on, off, up, down or a percentage.
  final String mode;

  /// Another app comes to the front and makes sound, so a spoken talk ends.
  bool get starts =>
      action == 'play' || action == 'resume' || action == 'navigate' || calls;

  /// The phone app comes to the front. Stopping Kevin while he speaks stops
  /// this too.
  bool get calls => _calls.contains(action);

  /// The clock app comes to the front, so a spoken talk ends.
  bool get opensClock => _opensClock.contains(action);

  /// It makes no sound, so it does not wait until Kevin has finished
  /// speaking.
  bool get comesBeforeSpeech =>
      action == 'timer' ||
      action == 'alarm' ||
      opensClock ||
      _phoneSettings.contains(action);

  @override
  bool operator ==(Object other) =>
      other is MusicStep &&
      other.action == action &&
      other.search == search &&
      other.mode == mode;
  @override
  int get hashCode => Object.hash(action, search, mode);
  @override
  String toString() => 'MusicStep($action, $search, $mode)';
}

const travelModes = {'driving', 'walking', 'bicycling', 'two-wheeler'};

/// "hour:minute" from two numbers of a form, or null when they are no time.
String? _time(Object? hour, Object? minute) {
  if (hour is! int || minute is! int) return null;
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
  return '$hour:$minute';
}

/// The step that cancels or changes an alarm or a timer, or null.
MusicStep? _cancelStep(Map<dynamic, dynamic> form) {
  final time = _time(form['hour'], form['minute']);
  switch (form['do']) {
    case 'cancel_timer':
      return const MusicStep('cancel_timer');
    case 'change_alarm':
      final oldTime = _time(form['old_hour'], form['old_minute']);
      if (oldTime == null || time == null) return null;
      return MusicStep('change_alarm', oldTime, time);
    case 'cancel_alarm':
      final which = form['which'];
      if (which == 'next' || which == 'all' || which == 'only') {
        return MusicStep('cancel_alarm', '', '$which');
      }
      if (which != 'time' || time == null) return null;
      return MusicStep('cancel_alarm', '', time);
  }
  return null;
}

/// The step that changes a setting of the phone or looks up a contact, or
/// null.
MusicStep? _phoneStep(Map<dynamic, dynamic> form) {
  final setting = '${form['do']}';
  if (setting == 'call_contact') {
    final name = '${form['name'] ?? ''}'.trim();
    if (name.isEmpty || name.length > _longestName) return null;
    return MusicStep(setting, name);
  }
  final value = '${form['value']}';
  if (setting == 'flashlight' || setting == 'do_not_disturb') {
    if (value != 'on' && value != 'off') return null;
    return MusicStep(setting, '', value);
  }
  if (setting != 'brightness') return null;
  final isPercentage = RegExp(r'^(?:\d{1,2}|100)$').hasMatch(value);
  if (value != 'up' && value != 'down' && !isPercentage) return null;
  return MusicStep(setting, '', value);
}

/// The step in a music tool's answer, or null when it is not one.
MusicStep? musicStep(String toolOutput) {
  final first = toolOutput.split('\n').first.trim();
  if (!first.startsWith('{')) return null;
  try {
    final form = jsonDecode(first);
    if (form is Map && form['device'] == 'maps' && form['do'] == 'navigate') {
      final to = '${form['to'] ?? ''}'.trim();
      final mode = '${form['mode'] ?? 'driving'}';
      if (to.isEmpty || to.length > 120) return null;
      return MusicStep(
        'navigate',
        to,
        travelModes.contains(mode) ? mode : 'driving',
      );
    }
    if (form is Map && form['device'] == 'phone') return _phoneStep(form);
    if (form is Map && form['device'] == 'clock') {
      final cancelStep = _cancelStep(form);
      if (cancelStep != null) return cancelStep;
      final label = '${form['label'] ?? ''}'.trim();
      if (label.length > 40) return null;
      final seconds = form['seconds'],
          hour = form['hour'],
          minute = form['minute'];
      if (form['do'] == 'timer' &&
          seconds is int &&
          seconds >= 1 &&
          seconds <= 86400) {
        return MusicStep('timer', label, '$seconds');
      }
      if (form['do'] == 'alarm' &&
          hour is int &&
          minute is int &&
          hour >= 0 &&
          hour <= 23 &&
          minute >= 0 &&
          minute <= 59) {
        return MusicStep('alarm', label, '$hour:$minute');
      }
      return null;
    }
    if (form is! Map || form['device'] != 'music') return null;
    final action = '${form['do']}';
    if (!musicActions.contains(action)) return null;
    if (action != 'play') return MusicStep(action);
    final search = '${form['search'] ?? ''}'.trim();
    if (search.isEmpty || search.length > 100) return null;
    return MusicStep(action, search);
  } on FormatException {
    return null;
  }
}

const _channel = MethodChannel('io.github.kevin_the_llm.kevin/music');

/// Does one step on this device. Returns words for the person when it did
/// not work, or null. Tests put a fake here.
Future<String?> Function(MusicStep) runMusic = _onDevice;

Future<String?> _onDevice(MusicStep step) async {
  if (!Platform.isAndroid) return 'Music works on Android only.';
  try {
    final String? no = switch (step.action) {
      'play' => await _channel.invokeMethod<String>('play', {
        'search': step.search,
      }),
      'navigate' => await _channel.invokeMethod<String>('navigate', {
        'to': step.search,
        'mode': step.mode,
      }),
      'timer' => await _channel.invokeMethod<String>('timer', {
        'seconds': int.parse(step.mode),
        'label': step.search,
      }),
      'alarm' => await _channel.invokeMethod<String>('alarm', {
        'hour': int.parse(step.mode.split(':')[0]),
        'minute': int.parse(step.mode.split(':')[1]),
        'label': step.search,
      }),
      'cancel_alarm' => await _cancelAlarm(step.mode),
      'change_alarm' => await _channel.invokeMethod<String>('changeAlarm', {
        'oldHour': int.parse(step.search.split(':')[0]),
        'oldMinute': int.parse(step.search.split(':')[1]),
        'hour': int.parse(step.mode.split(':')[0]),
        'minute': int.parse(step.mode.split(':')[1]),
      }),
      'cancel_timer' => await _channel.invokeMethod<String>('cancelTimer'),
      'flashlight' => await _channel.invokeMethod<String>('flashlight', {
        'isOn': step.mode == 'on',
      }),
      'do_not_disturb' => await _channel.invokeMethod<String>('doNotDisturb', {
        'isOn': step.mode == 'on',
      }),
      'call' => await _channel.invokeMethod<String>('callContact', {
        'number': step.search,
      }),
      'dial' => await _dial(step.search),
      'call_contact' => await _findAndDial(step.search),
      'brightness' => await _channel.invokeMethod<String>('brightness', {
        'value': step.mode,
      }),
      _ => await _channel.invokeMethod<String>('key', {'action': step.action}),
    };
    if (_phoneSettings.contains(step.action)) {
      return settingProblem(step.action, no);
    }
    if (step.action == 'call_contact') return no;
    final app = switch (step.action) {
      'call' || 'dial' => 'A phone app',
      'navigate' => 'A maps app',
      'timer' || 'alarm' => 'A clock app',
      _ when step.opensClock => 'A clock app',
      _ => 'YouTube Music',
    };
    return switch (no) {
      null => null,
      'missing' => '$app is not on this device.',
      _ => '$app did not answer.',
    };
  } on PlatformException {
    return 'The music app did not answer.';
  }
}

Future<String?> _dial(String number) =>
    _channel.invokeMethod<String>('dialContact', {'number': number});

/// Opens the phone app with the number of the contact called [name]. Returns
/// words for the person when it did not, or null.
Future<String?> _findAndDial(String name) async {
  final PhoneBook? book;
  try {
    book = await readPhoneBook();
  } on ContactsRefused {
    return contactsRefused;
  }
  if (book == null) return "This device can't call.";
  final choice = await pickNumber(name, book);
  if (!choice.found) return "I can't find $name in your contacts.";
  final number = choice.picked;
  if (number == null) return "Okay, I won't call anyone.";
  final problem = await _dial(number.number);
  return problem == null ? null : "I couldn't open the phone app.";
}

/// Cancels the alarm at a time like "7:0", or the next, all or only one.
Future<String?> _cancelAlarm(String which) {
  final time = which.split(':');
  if (time.length != 2) {
    return _channel.invokeMethod<String>('cancelAlarm', {'which': which});
  }
  return _channel.invokeMethod<String>('cancelAlarmAt', {
    'hour': int.parse(time[0]),
    'minute': int.parse(time[1]),
  });
}

/// Words for why [setting] did not change, from the phone's short word [no].
/// Null when it did change.
String? settingProblem(String setting, String? no) {
  final name = switch (setting) {
    'flashlight' => 'the flashlight',
    'do_not_disturb' => 'Do Not Disturb',
    _ => 'the brightness',
  };
  return switch (no) {
    null => null,
    'not_allowed' =>
      "I can't change $name yet. Allow Kevin on the page I opened, "
          'then ask me again.',
    'still_on' =>
      "Do Not Disturb is still on, because I didn't turn it on. "
          "Turn it off in your phone's quick settings.",
    'missing' => 'This device has no flashlight.',
    'busy' => "The camera is in use, so I can't change the flashlight now.",
    _ => "I couldn't change $name.",
  };
}

/// Does all steps of one answer, in order. Returns the first problem, or null.
Future<String?> runMusicSteps(List<MusicStep> steps) async {
  for (final s in steps) {
    final no = await runMusic(s);
    if (no != null) return no;
  }
  return null;
}

/// Does the steps of one answer for the clock app and the phone's settings,
/// and leaves its other steps. Returns the first problem, or null.
Future<String?> runStepsBeforeSpeech(List<MusicStep> steps) =>
    runMusicSteps(steps.where((step) => step.comesBeforeSpeech).toList());

/// Does the steps of one answer that wait until Kevin has finished speaking.
/// Returns the first problem, or null.
Future<String?> runStepsAfterSpeech(List<MusicStep> steps) =>
    runMusicSteps(steps.where((step) => !step.comesBeforeSpeech).toList());

// --- the phone itself, for the assistant panel (voice.dart) -------------------

/// True when the phone is locked. Tests put a fake here.
Future<bool> Function() phoneLocked = () async {
  if (!Platform.isAndroid) return false;
  // No answer counts as locked: a wrong "locked" only asks for an unlock,
  // a wrong "open" would run a full ask on a locked phone.
  try {
    return await _channel.invokeMethod<bool>('locked') ?? true;
  } catch (_) {
    return true;
  }
};

/// Asks the person to unlock the phone (the PIN or the finger).
Future<void> Function() askUnlock = () async {
  try {
    await _channel.invokeMethod<void>('unlock');
  } catch (_) {}
};

/// Opens the Kevin app itself, from the assistant panel.
Future<void> openKevin() async {
  try {
    await _channel.invokeMethod<void>('openApp');
  } catch (_) {}
}

/// What Kevin may say when the phone locked after the ask: only an answer
/// that used no tool (plain chat, the weather). The house, errands, memories
/// and the rest can do or tell things meant for the owner, so such an answer
/// waits for the unlock.
bool safeOnLockScreen(List<String> tools) => tools.isEmpty;
