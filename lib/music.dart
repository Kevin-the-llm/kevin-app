// Kevin plays music on this phone or tablet, in YouTube Music, starts
// directions in Kevin Maps or Google Maps (a "navigate" step, device "maps"),
// and sets a timer or an alarm in the clock app ("timer" and "alarm", device
// "clock").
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

/// One thing for an app on this device: the music app, or Kevin Maps
/// or Google Maps ("navigate").
class MusicStep {
  const MusicStep(this.action, [this.search = '', this.mode = '']);
  final String action;

  /// What to look for ("play"), where to go ("navigate"), or what a timer
  /// or an alarm is for.
  final String search;

  /// How to travel, for "navigate": driving, walking, bicycling, two-wheeler.
  /// For "timer": its seconds. For "alarm": its time, as "hour:minute".
  final String mode;

  /// Another app comes to the front and makes sound, so a spoken talk ends.
  bool get starts =>
      action == 'play' || action == 'resume' || action == 'navigate';

  /// The clock app does it in the background and makes no sound yet, so it
  /// does not wait until Kevin has finished speaking.
  bool get isForClock => action == 'timer' || action == 'alarm';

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
    if (form is Map && form['device'] == 'clock') {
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
      _ => await _channel.invokeMethod<String>('key', {'action': step.action}),
    };
    final app = switch (step.action) {
      'navigate' => 'A maps app',
      'timer' || 'alarm' => 'A clock app',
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

/// Does all steps of one answer, in order. Returns the first problem, or null.
Future<String?> runMusicSteps(List<MusicStep> steps) async {
  for (final s in steps) {
    final no = await runMusic(s);
    if (no != null) return no;
  }
  return null;
}

/// Sets the timers and alarms of one answer, and leaves its other steps.
/// Returns the first problem, or null.
Future<String?> runClockSteps(List<MusicStep> steps) =>
    runMusicSteps(steps.where((step) => step.isForClock).toList());

/// Does the steps of one answer that wait until Kevin has finished speaking.
/// Returns the first problem, or null.
Future<String?> runStepsAfterSpeech(List<MusicStep> steps) =>
    runMusicSteps(steps.where((step) => !step.isForClock).toList());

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
