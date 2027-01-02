// Nudges on the phone.
//
// Kevin's server sends each nudge to this person's OWN topic on the house's
// ntfy server (one topic per person, each with its own login). This file lets
// the phone listen: after sign-in the app asks the errand runner for this
// person's topic and login, keeps them in Android's encrypted storage, and
// checks the topic about every 15 minutes, also when the app is closed
// (Android WorkManager). What is new shows as a normal phone notification.
// The same check gets the coming reminders (reminders.dart) and the memories
// and tasks that wait for a yes (memory_questions.dart, task_questions.dart),
// for every login.
//
// When the server cannot be reached, the check finds nothing and tries
// again later. ntfy keeps messages for 12 hours, so a nudge
// sent while the phone was away still shows when it is back.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';
import 'package:workmanager/workmanager.dart';

import 'api.dart';
import 'day_copy.dart';
import 'demo_api.dart';
import 'home_ca.dart';
import 'memory_questions.dart';
import 'task_questions.dart';
import 'notifications.dart';
import 'reminders.dart';
import 'shared_login.dart';
import 'store.dart';

const _task = 'kevin-nudges';
const _channel = AndroidNotificationChannel(
  'nudges',
  'Nudges from Kevin',
  description: 'Short reminders Kevin sends a few times a day.',
  importance: Importance.high,
);

/// How one nudge with [text] is shown.
AndroidNotificationDetails nudgeDetails(String text) =>
    kevinNotification(_channel, text);

class PushLogin {
  const PushLogin(this.topic, this.user, this.password);
  final String topic, user, password;

  static PushLogin? from(dynamic json) {
    if (json is! Map) return null;
    final t = json['topic'], u = json['user'], p = json['password'];
    if (t is! String || t.isEmpty || !RegExp(r'^[\w-]{1,64}$').hasMatch(t)) {
      return null;
    }
    return PushLogin(t, u is String ? u : '', p is String ? p : '');
  }

  Map<String, String> toJson() => {
    'topic': topic,
    'user': user,
    'password': password,
  };
}

class Nudge {
  const Nudge(
    this.id,
    this.time,
    this.title,
    this.text, {
    this.reminderId,
    this.link,
  });
  final String id, title, text;
  final int time;

  /// The reminder this is about, if it is one.
  final String? reminderId;

  /// Opens the item Kevin read it in, or null.
  final String? link;
}

/// The messages in ntfy's poll answer: one JSON object per line. Only real
/// messages; "open" and "keepalive" lines are skipped. Oldest first.
List<Nudge> parsePoll(String body) {
  final out = <Nudge>[];
  for (final line in const LineSplitter().convert(body)) {
    if (line.trim().isEmpty) continue;
    try {
      final m = jsonDecode(line);
      if (m is Map && m['event'] == 'message' && m['id'] is String) {
        out.add(
          Nudge(
            m['id'] as String,
            m['time'] is int ? m['time'] as int : 0,
            withoutDirectionMarks('${m['title'] ?? 'Kevin'}'),
            withoutDirectionMarks('${m['message'] ?? ''}'),
            reminderId: _reminderIdIn(m['tags']),
            link: m['click'] is String ? m['click'] as String : null,
          ),
        );
      }
    } on FormatException {
      continue;
    }
  }
  out.sort((a, b) => a.time.compareTo(b.time));
  return out;
}

/// The reminder that the server named in a push's tags, or null.
String? _reminderIdIn(Object? tags) {
  if (tags is! List) return null;
  const start = 'reminder-';
  for (final tag in tags) {
    if (tag is String && tag.startsWith(start)) {
      return tag.substring(start.length);
    }
  }
  return null;
}

/// [news] without the reminders that rang on this phone by themselves. An
/// alarm that still waits is for an old time: the reminder was moved.
List<Nudge> withoutRungReminders(
  List<Nudge> news,
  Map<String, DateTime> seen,
  DateTime now,
) {
  final toShow = <Nudge>[];
  for (final nudge in news) {
    final alarmAt = seen[nudge.reminderId];
    final hasRung = alarmAt != null && !alarmAt.isAfter(now);
    if (!hasRung) toShow.add(nudge);
  }
  return toShow;
}

/// Shows what is new on this person's topic. Returns how many were shown.
Future<int> checkNudges() async {
  if (await Store.nudgesOff()) return 0;
  final ntfy = await Store.ntfy();
  final login = PushLogin.from(await Store.pushLogin());
  if (ntfy == null || login == null) return 0;
  final seen = await Store.pushSeen();
  final since = sinceFor(seen, login.topic);
  final uri = Uri.parse('$ntfy/${login.topic}/json')
      .replace(queryParameters: {'poll': '1', 'since': since});
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await http.getUrl(uri);
    if (login.user.isNotEmpty) {
      req.headers.set(
        HttpHeaders.authorizationHeader,
        'Basic ${base64Encode(utf8.encode('${login.user}:${login.password}'))}',
      );
    }
    final res = await req.close().timeout(const Duration(seconds: 20));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) return 0;
    final news = withoutShown(parsePoll(body), seen, login.topic);
    if (news.isEmpty) return 0;
    await prepareNotifications(_channel);
    final seenReminders =
        await Store.seenReminders() ?? const <String, DateTime>{};
    final toShow = withoutRungReminders(news, seenReminders, DateTime.now());
    for (final n in toShow) {
      await phoneNotifications.show(
        id: n.id.hashCode & 0x7fffffff,
        title: n.title,
        body: n.text,
        notificationDetails: NotificationDetails(android: nudgeDetails(n.text)),
        payload: n.link,
      );
    }
    final newIds = [for (final n in news) n.id];
    await Store.setPushSeen(markSeen(seen, login.topic, newIds));
    await rememberPushedReminders([for (final n in toShow) ?n.reminderId]);
    return toShow.length;
  } finally {
    http.close(force: true);
  }
}

/// Runs in the background, also when the app is closed.
@pragma('vm:entry-point')
void nudgeTask() {
  Workmanager().executeTask((task, input) async {
    try {
      WidgetsFlutterBinding.ensureInitialized();
      await Store.prepare();
      await loadHomeCa();
      sharedLogin = SharedLogin();
      await _checkRemindersAndMemories();
      await checkNudges();
    } catch (_) {
      // Away from home, server busy: the next check tries again.
    }
    return true;
  });
}

/// Before the pushes, so a reminder that has an alarm by now is not also shown
/// as a push.
Future<void> _checkRemindersAndMemories() async {
  final api = await savedApi();
  if (api == null || !api.hasLogin) {
    await forgetReminders();
    await forgetQuestions();
    await forgetTaskQuestions();
    return;
  }
  await refreshReminders(api);
  await refreshDayCopy(api);
  await askAboutMemories(api);
  await askAboutTasks(api, onButton: answerFromNotification);
}

bool get _inTest => Platform.environment.containsKey('FLUTTER_TEST');

/// After sign-in: ask may-we-notify, start the background check, and check
/// once now. Every part may fail quietly; the app works the same without it.
Future<void> startNudges(Api api) async {
  if (_inTest || !Platform.isAndroid || api is DemoApi) return;
  // First, so that a tap does not wait for the network.
  await _openTappedSource();
  if (await Store.nudgesOff()) return;
  await _listenForPushes(api);
  // A sign-out or "nudges off" during those calls wins.
  if (!await nudgesStillWanted(api)) return;
  try {
    await prepareNotifications(_channel);
    await androidNotifications()?.requestNotificationsPermission();
    await Workmanager().initialize(nudgeTask);
    await Workmanager().registerPeriodicTask(
      _task,
      _task,
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(networkType: NetworkType.connected),
    );
    await refreshReminders(api);
    await checkNudges();
  } catch (_) {
    // No network: the background check tries again.
  }
}

/// Opens what Kevin read, when a tap on a notification started the app.
Future<void> _openTappedSource() async {
  try {
    await prepareNotifications(_channel);
    await openSourceOfStart();
  } catch (_) {
    // The app is open anyway, and the nudges must still start.
  }
}

/// Gets this person's topic and its login. An account without a topic still
/// gets its reminders.
Future<void> _listenForPushes(Api api) async {
  try {
    final login = PushLogin.from(await api.pushLogin());
    if (login == null) return;
    // The topic login goes only to the ntfy server the chat server lists.
    final ntfy = listedAddress(await api.serverList(), 'ntfy');
    if (ntfy == null) return;
    // A sign-out or "nudges off" during those calls wins.
    if (!await nudgesStillWanted(api)) return;
    await Store.setNtfy(ntfy);
    await Store.setPushLogin(login.toJson());
  } catch (_) {
    // No topic for this account, or no network.
  }
}

/// After sign-out: stop listening, forget the topic login and take back the
/// alarms. Which nudges were shown is kept: the same person signing in again
/// must not get them all a second time.
Future<void> stopNudges() async {
  if (_inTest || !Platform.isAndroid) return;
  await Store.setPushLogin(null);
  await _stopChecks();
}

Future<void> _stopChecks() async {
  try {
    await Workmanager().cancelByUniqueName(_task);
  } catch (_) {}
  await forgetReminders();
  await forgetQuestions();
  await forgetTaskQuestions();
}

/// True while this account is signed in and wants nudges on this phone.
Future<bool> nudgesStillWanted(Api api) async =>
    api.hasLogin && !await Store.nudgesOff();

/// The switch on the settings page: nudges and reminders on this phone, or
/// none. Off stops the background check and takes back the alarms; on starts
/// it again like after a sign-in.
Future<void> setNudgesOn(Api api, bool on) async {
  await Store.setNudgesOff(!on);
  if (on) return startNudges(api);
  if (_inTest || !Platform.isAndroid) return;
  await _stopChecks();
}

/// Where to start reading [topic]: after the last nudge shown from it. The
/// first time this phone listens to it: what ntfy still keeps (12 hours), so
/// a nudge sent before the phone started to listen is not lost.
String sinceFor(Map<String, List<String>> seen, String topic) {
  final shownIds = seen[topic] ?? const [];
  return shownIds.isEmpty ? '12h' : shownIds.last;
}

/// [news] from [topic] without the nudges this phone already showed. ntfy
/// answers "after this nudge" also with others sent in the same second, so
/// two sent together would bring each other back at every check.
List<Nudge> withoutShown(
  List<Nudge> news,
  Map<String, List<String>> seen,
  String topic,
) {
  final shownIds = seen[topic] ?? const [];
  return [
    for (final nudge in news)
      if (!shownIds.contains(nudge.id)) nudge,
  ];
}

/// More than ntfy sends again: only those of one second come back.
const _mostShownIds = 50;

/// [seen] with [newIds] as the last nudges shown from [topic], newest last.
Map<String, List<String>> markSeen(
  Map<String, List<String>> seen,
  String topic,
  List<String> newIds,
) {
  final shownIds = [...?seen[topic], ...newIds];
  final tooMany = shownIds.length - _mostShownIds;
  if (tooMany > 0) shownIds.removeRange(0, tooMany);
  return {...seen, topic: shownIds};
}
