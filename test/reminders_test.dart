import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/reminders.dart';
import 'package:kevin/settings.dart';
import 'package:kevin/store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import 'screens_test.dart' show FakeApi, app, fakePhoneStorage;

final now = DateTime.utc(2026, 12, 26, 17);

Reminder reminderIn(String id, Duration fromNow) =>
    Reminder(id, now.add(fromNow), 'Take the bins out');

List<String> ids(List<Reminder> reminders) => [
  for (final reminder in reminders) reminder.id,
];

void main() {
  testWidgets('Kevin Tasks hears only of answers that used the errand tools', (
    tester,
  ) async {
    const phone = MethodChannel('io.github.kevin_the_llm.kevin/music');
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(phone, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(phone, null));

    await tellKevinTasks(const ['wikipedia', 'weather']);
    expect(calls, isEmpty);
    await tellKevinTasks(const ['errands']);
    expect(calls, ['tellKevinTasks']);
  });

  setUp(() => KevinAvatar.live = false);

  group('the plan', () {
    const hour = Duration(hours: 1);

    test('coming reminders get an alarm, and again at each refresh', () {
      final listed = [reminderIn('new', hour), reminderIn('known', hour * 2)];
      final plan = planReminders(listed, {'known': now.add(hour)}, now);
      expect(ids(plan.toSet), ['new', 'known']);
      expect(plan.missed, isEmpty);
      expect(plan.seen['known'], now.add(hour * 2));
    });

    test('one that passed before this phone knew of it shows as missed', () {
      final listed = [reminderIn('rang', -hour), reminderIn('missed', -hour)];
      final plan = planReminders(listed, {'rang': now.subtract(hour)}, now);
      expect(ids(plan.missed), ['missed']);
      expect(plan.toSet, isEmpty);
      final again = planReminders(listed, plan.seen, now);
      expect(again.missed, isEmpty);
    });

    test('a new sign-in does not bring back what already rang', () {
      final plan = planReminders([reminderIn('rang', -hour)], null, now);
      expect(plan.missed, isEmpty);
      expect(plan.seen.keys, ['rang']);
    });

    test('one moved to an earlier time that passed shows now, not later', () {
      final listed = [reminderIn('moved', -hour)];
      final plan = planReminders(listed, {'moved': now.add(hour)}, now);
      expect(plan.toCancel, ['moved']);
      expect(ids(plan.missed), ['moved']);
      expect(planReminders(listed, plan.seen, now).missed, isEmpty);
    });

    test('a cancelled reminder loses its alarm', () {
      final plan = planReminders([], {'gone': now.add(hour)}, now);
      expect(plan.toCancel, ['gone']);
      expect(plan.seen, isEmpty);
    });

    test('one that rang is remembered until its push cannot come any more', () {
      final seen = {
        'today': now.subtract(hour),
        'last week': now.subtract(const Duration(days: 7)),
      };
      final plan = planReminders([], seen, now);
      expect(plan.toCancel, isEmpty);
      expect(plan.seen.keys, ['today']);
    });
  });

  test('a reminder keeps its notification number', () {
    expect(notificationId('e3fa91c0b2d'), 0x1c0b2d | 0x9000000);
    expect(notificationId('e3fa91c0b2e'), isNot(notificationId('e3fa91c0b2d')));
  });

  test('an alarm in UTC is at the same moment', () {
    final at = DateTime.parse('2026-12-26T17:00-06:00');
    final alarm = tz.TZDateTime.from(at, tz.UTC);
    expect(alarm.isAtSameMomentAs(at), isTrue);
    expect(alarm.isUtc, isTrue);
  });

  test('a reminder with a missing part is skipped', () {
    final good = Reminder.from({
      'id': 'e1',
      'at': '2026-12-26T17:00-06:00',
      'text': 'Pay \u202Ewon',
    });
    expect(good?.at.toUtc(), DateTime.utc(2026, 12, 26, 23));
    expect(good?.text, 'Pay won');
    expect(Reminder.from({'id': 'e1', 'at': 'soon', 'text': 'x'}), isNull);
    expect(Reminder.from({'id': 'e1', 'at': '2026-12-26T17:00Z'}), isNull);
    expect(Reminder.from('x'), isNull);
  });

  testWidgets('the reminders seen are kept on the phone', (t) async {
    fakePhoneStorage(t);
    expect(await Store.seenReminders(), isNull);
    await Store.setSeenReminders({'e1': now});
    expect(await Store.seenReminders(), {'e1': now});
    await Store.setSeenReminders({});
    expect(await Store.seenReminders(), isEmpty);
    await Store.setSeenReminders(null);
    expect(await Store.seenReminders(), isNull);
  });

  testWidgets('settings offer exact alarms only when Android says no', (
    t,
  ) async {
    fakePhoneStorage(t);
    final real = canRingOnTime;
    addTearDown(() => canRingOnTime = real);
    var allowed = false;
    canRingOnTime = () async => allowed;
    await t.pumpWidget(app(SettingsScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    final offer = find.text('Reminders can ring a few minutes late');
    await t.scrollUntilVisible(
      offer,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    // Back from Android's page, with the permission.
    allowed = true;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(offer, findsNothing);
  });
}
