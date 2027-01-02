// Reminders that ring on time.
//
// The server lists this person's coming reminders ("remind me at 5"), and the
// phone sets an alarm for each one, so it rings with no network too. The app
// asks for the list at the start, after each answer, and in the background
// check (nudges.dart).
//
// With Kevin Tasks on the server, "remind me at 5" makes a task there, and Kevin
// Tasks rings for it. This app then only tells Kevin Tasks that there is news.
//
// The server also pushes a reminder when it is due. The app keeps the ids of
// the reminders it has seen, so none shows twice.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'api.dart';
import 'found_in.dart';
import 'notifications.dart';
import 'shared_login.dart';
import 'store.dart';

const _channel = AndroidNotificationChannel(
  'reminders',
  'Reminders from Kevin',
  description: 'What you asked Kevin to remind you of, at its time.',
  importance: Importance.high,
);

/// How long a reminder that rang is remembered. A push for it can wait for the
/// end of the quiet hours and then for the phone.
const _keepAfterRinging = Duration(days: 2);

/// What to do with the reminders the server listed.
class ReminderPlan {
  /// They get an alarm. One that has an alarm already gets it again, because
  /// its time or the phone's permission can have changed.
  final toSet = <Reminder>[];

  /// Their time passed before this phone knew of them.
  final missed = <Reminder>[];

  /// Ids of the reminders whose alarm must not ring any more.
  final toCancel = <String>[];

  /// Each reminder this phone has seen, with its time.
  final seen = <String, DateTime>{};
}

/// Compares the server's list with the reminders this phone has [seen] (null:
/// it never got a list for this sign-in).
ReminderPlan planReminders(
  List<Reminder> listed,
  Map<String, DateTime>? seen,
  DateTime now,
) {
  final plan = ReminderPlan();
  for (final reminder in listed) {
    plan.seen[reminder.id] = reminder.at;
    if (reminder.at.isAfter(now)) {
      plan.toSet.add(reminder);
      continue;
    }
    // At a new sign-in the old ones may have rung already.
    if (seen == null) continue;
    final alarmAt = seen[reminder.id];
    if (alarmAt == null) {
      plan.missed.add(reminder);
    } else if (alarmAt.isAfter(now)) {
      // Moved to an earlier time that passed: its alarm would ring too late.
      plan.toCancel.add(reminder.id);
      plan.missed.add(reminder);
    }
  }
  if (seen == null) return plan;
  seen.forEach((id, at) {
    if (plan.seen.containsKey(id)) return;
    if (at.isAfter(now)) {
      plan.toCancel.add(id);
    } else if (now.difference(at) < _keepAfterRinging) {
      plan.seen[id] = at;
    }
  });
  return plan;
}

/// The phone's number for a reminder's notification. The end of the server's
/// id, because a Dart hash can change with the next version of the app.
int notificationId(String reminderId) {
  final lastDigits = RegExp(r'[0-9a-f]{7}$').firstMatch(reminderId);
  if (lastDigits == null) return reminderId.hashCode & 0x7fffffff;
  return int.parse(lastDigits.group(0)!, radix: 16);
}

bool get _canRing =>
    Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST');

const _phone = MethodChannel('io.github.kevin_the_llm.kevin/music');

/// The name among the tools of an answer for the server whose tools make tasks.
const _errandServer = 'errands';

/// Lets Kevin Tasks on this phone get its news, when an answer with [tools] can
/// have made or changed a task. Without that app it does nothing.
Future<void> tellKevinTasks(List<String> tools) async {
  if (!tools.contains(_errandServer)) return;
  try {
    await _phone.invokeMethod<void>('tellKevinTasks');
  } on PlatformException {
    // Kevin Tasks looks by itself too, only later.
  } on MissingPluginException {
    // Not an Android phone.
  }
}

/// Gets the reminders from the server and sets their alarms. True when a new
/// one can ring late, because Android does not let the app set exact alarms.
Future<bool> refreshReminders(Api api) async {
  if (!_canRing || await Store.nudgesOff()) return false;
  try {
    // The demo has no saved login, so it sets no alarms.
    if (!await isSignedIn()) return false;
    final listed = await api.reminders();
    return await Store.alone(() => _setAlarms(listed));
  } catch (_) {
    // No network, or an older server: the alarms already set still ring.
    return false;
  }
}

Future<bool> _setAlarms(List<Reminder> listed) async {
  // A sign-out or "nudges off" while the server answered wins.
  if (await Store.nudgesOff() || !await isSignedIn()) return false;
  final seen = await Store.seenReminders();
  final plan = planReminders(listed, seen, DateTime.now());
  await prepareNotifications(_channel);
  for (final id in plan.toCancel) {
    await phoneNotifications.cancel(id: notificationId(id));
  }
  for (final reminder in plan.missed) {
    await phoneNotifications.show(
      id: notificationId(reminder.id),
      title: 'Missed reminder',
      body: withSource(reminder.text, reminder.source),
      notificationDetails: _details(reminder),
      payload: reminder.link,
    );
  }
  final isExact = await canRingOnTime();
  for (final reminder in plan.toSet) {
    await _setAlarm(reminder, isExact: isExact);
  }
  await Store.setSeenReminders(plan.seen);
  if (isExact) return false;
  return plan.toSet.any((r) => !(seen?.containsKey(r.id) ?? false));
}

Future<void> _setAlarm(Reminder reminder, {required bool isExact}) =>
    phoneNotifications.zonedSchedule(
      id: notificationId(reminder.id),
      scheduledDate: tz.TZDateTime.from(reminder.at, tz.UTC),
      title: 'Reminder',
      body: withSource(reminder.text, reminder.source),
      notificationDetails: _details(reminder),
      payload: reminder.link,
      androidScheduleMode: isExact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
    );

NotificationDetails _details(Reminder reminder) => NotificationDetails(
  android: kevinNotification(
    _channel,
    withSource(reminder.text, reminder.source),
  ),
);

/// Remembers reminders that showed as a push, so neither an alarm nor the
/// server's list brings them up again.
Future<void> rememberPushedReminders(List<String> ids) async {
  if (ids.isEmpty) return;
  await Store.alone(() async {
    final seen = await Store.seenReminders();
    if (seen == null) return;
    for (final id in ids) {
      await phoneNotifications.cancel(id: notificationId(id));
      seen[id] = DateTime.now();
    }
    await Store.setSeenReminders(seen);
  });
}

/// Takes back every alarm: after a sign-out, or when the person turned
/// Kevin's notifications off.
Future<void> forgetReminders() async {
  if (!_canRing) return;
  await Store.alone(() async {
    final seen = await Store.seenReminders() ?? const {};
    for (final id in seen.keys) {
      await phoneNotifications.cancel(id: notificationId(id));
    }
    await Store.setSeenReminders(null);
  });
}

/// True when Android lets the app ring at the exact minute. A test sets its
/// own answer.
Future<bool> Function() canRingOnTime = _canSetExactAlarms;

Future<bool> _canSetExactAlarms() async {
  if (!_canRing) return true;
  return await androidNotifications()?.canScheduleExactNotifications() ?? true;
}

/// Opens Android's page where the person lets Kevin set exact alarms.
Future<void> askToRingOnTime() async {
  await androidNotifications()?.requestExactAlarmsPermission();
}
