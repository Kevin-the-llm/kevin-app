// Alarms to cancel and phone settings without a connection. The sentences are
// the same as in the server's tests/test_errand_quick_phone.py.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/music.dart';
import 'package:kevin/quick_phone.dart';

MusicStep? step(String ask) => quickPhone(ask)?.steps.single;

void main() {
  test('alarms are cancelled', () {
    const whichOf = {
      'Cancel my alarm': 'only',
      'Hey Kevin, turn off my alarm please': 'only',
      'cancel my next alarm': 'next',
      'delete all my alarms': 'all',
      'turn off my alarms': 'all',
      'cancel my 7 a.m. alarm': '7:0',
      'cancel the alarm for 6:30 pm': '18:30',
      'turn off my alarm at 7 in the morning': '7:0',
    };
    for (final MapEntry(key: ask, value: which) in whichOf.entries) {
      expect(step(ask), MusicStep('cancel_alarm', '', which), reason: ask);
    }
  });

  test('an alarm moves', () {
    for (final ask in [
      'change my 7 am alarm to 7:30 am',
      'move my alarm from 7 am to 7:30 am',
    ]) {
      expect(
        step(ask),
        const MusicStep('change_alarm', '7:0', '7:30'),
        reason: ask,
      );
    }
  });

  test('timers', () {
    for (final ask in [
      'cancel the timer',
      'Stop my timer.',
      'cancel all timers',
    ]) {
      expect(step(ask), const MusicStep('cancel_timer'), reason: ask);
    }
  });

  test('settings change', () {
    const settingOf = {
      'turn on the flashlight': ('flashlight', 'on'),
      'Flashlight off!': ('flashlight', 'off'),
      'switch my torch on': ('flashlight', 'on'),
      'turn on do not disturb': ('do_not_disturb', 'on'),
      'turn do not disturb mode off': ('do_not_disturb', 'off'),
      'disable DND': ('do_not_disturb', 'off'),
      'set the screen brightness to 50%': ('brightness', '50'),
      'set my phone’s brightness to twenty percent': ('brightness', '20'),
      'screen brightness to max': ('brightness', '100'),
      'make the screen brighter': ('brightness', 'up'),
      'dim my screen': ('brightness', 'down'),
    };
    for (final MapEntry(key: ask, value: (setting, value))
        in settingOf.entries) {
      expect(step(ask), MusicStep(setting, '', value), reason: ask);
    }
  });

  test('any doubt is left to the model', () {
    const asks = [
      'turn off the alarm',
      'turn off the alarm at 7 pm',
      'cancel my 7 alarm',
      'cancel my morning alarm',
      'change my 7 am alarm to 7:30',
      'change my 7 am alarm to 7 am',
      'cancel the sprinkler timer',
      "don't cancel my alarm",
      'cancel my alarm and turn on the lights',
      'set the brightness to 50%',
      'dim the lights',
      'turn on the light',
      'turn on do not disturb for an hour',
      'turn on the flashlight at 9 pm',
      "don't turn on the flashlight",
      'set the screen brightness to 150',
      'set the screen brightness to something nice',
      '',
    ];
    for (final ask in asks) {
      expect(quickPhone(ask), isNull, reason: ask);
    }
  });

  test('the answer is what Kevin at home says', () {
    const answerOf = {
      'cancel my 7 am alarm':
          'I opened the clock app and asked it to cancel your 7:00 am alarm.',
      'change my 7 am alarm to 7:30 am':
          'I set an alarm for 7:30 am, and asked the clock app to cancel the '
          'one for 7:00 am.',
      'turn on dnd': 'Do Not Disturb is on.',
      'set the screen brightness to 50%': 'The screen brightness is 50%.',
    };
    for (final MapEntry(key: ask, value: answer) in answerOf.entries) {
      expect(quickPhone(ask)?.text, answer, reason: ask);
    }
  });
}
