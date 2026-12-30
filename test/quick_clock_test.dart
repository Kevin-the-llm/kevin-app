// Timers and alarms without a connection. The sentences are the same as in the
// server's tests/test_errand_quick_clock.py.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/music.dart';
import 'package:kevin/quick_clock.dart';

MusicStep? step(String ask) => quickClock(ask)?.steps.single;

void main() {
  test('plain timers are set', () {
    const secondsOf = {
      'Set a timer for 5 minutes.': 300,
      'Hey Kevin, set a timer for five minutes please': 300,
      'timer for 90 seconds': 90,
      '10 minute timer': 600,
      'start a twenty five minute timer': 1500,
      'set a timer for an hour and a half': 5400,
      'set a timer for 1 hour and 30 minutes': 5400,
      'set a timer for a minute and a half': 90,
      'set a timer for half an hour': 1800,
      'set a timer for 24 hours': 86400,
    };
    for (final MapEntry(key: ask, value: seconds) in secondsOf.entries) {
      expect(step(ask)?.action, 'timer', reason: ask);
      expect(step(ask)?.mode, '$seconds', reason: ask);
    }
  });

  test('a label is kept', () {
    expect(step('set a 10 minute timer for eggs')?.search, 'eggs');
    expect(step('set a timer for 5 minutes for the pasta')?.search, 'pasta');
  });

  test('the answer is what Kevin at home says', () {
    expect(
      quickClock('set a timer for 5 minutes')?.text,
      'The clock app on this phone now has a timer of 5 minutes.',
    );
    expect(
      quickClock('set a 61 minute timer for the big pot')?.text,
      'The clock app on this phone now has a timer of 1 hour 1 minute '
      '(big pot).',
    );
    expect(
      quickClock('set an alarm for 12:05 am')?.text,
      'The clock app on this phone now has an alarm for 12:05 am.',
    );
  });

  test('unclear or other timer asks set nothing', () {
    const asks = [
      'set a timer for a few minutes',
      'cancel the timer',
      'how long is left on the timer',
      'set a timer for 30 hours',
      'set a timer for 0 minutes',
      'set a timer for 99999999999999999999 minutes',
      'set a timer for eggs for 5 minutes',
      'remind me in 20 minutes',
      'set a timer',
      'turn on the tv for 10 minutes',
      '',
    ];
    for (final ask in asks) {
      expect(quickClock(ask), isNull, reason: ask);
    }
  });

  test('plain alarms are set', () {
    const timeOf = {
      'Set an alarm for 6:30 a.m.': '6:30',
      'set an alarm for 7 pm': '19:0',
      'alarm at 6.45 am': '6:45',
      'set an alarm for 18:00': '18:0',
      'set alarm for 7 in the morning': '7:0',
      'set an alarm for 9 tonight': '21:0',
      'set an alarm for 12 am': '0:0',
      'set an alarm for 12 tonight': '0:0',
      'set an alarm for 10 at night': '22:0',
      'set an alarm for 7 o’clock in the morning': '7:0',
      'wake me up at 7': '7:0',
      'wake me at 5:15': '5:15',
    };
    for (final MapEntry(key: ask, value: time) in timeOf.entries) {
      expect(step(ask)?.action, 'alarm', reason: ask);
      expect(step(ask)?.mode, time, reason: ask);
    }
  });

  test('unclear or other alarm asks set nothing', () {
    const asks = [
      'set an alarm for 7',
      'wake me up at 6:45 tomorrow',
      'turn off my alarm',
      'set an alarm for 13 pm',
      'set an alarm for 25:00',
      'set an alarm for 7:75 am',
      'what alarms do i have',
      'set an alarm for 2 at night',
    ];
    for (final ask in asks) {
      expect(quickClock(ask), isNull, reason: ask);
    }
  });
}
