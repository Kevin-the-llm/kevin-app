// Nudges on the phone.
//
// Kevin's server sends each nudge to this person's OWN topic on the house's
// ntfy server (one topic per person, each with its own login). This file lets
// the phone listen: after sign-in the app asks the errand runner for this
// person's topic and login, keeps them in Android's encrypted storage, and
// checks the topic about every 15 minutes, also when the app is closed
// (Android WorkManager). What is new shows as a normal phone notification.
//
// When the server cannot be reached, the check finds nothing and tries
// again later. ntfy keeps messages for 12 hours, so a nudge
// sent while the phone was away still shows when it is back.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';

import 'api.dart';
import 'store.dart';

const _task = 'kevin-nudges';
const _channel = AndroidNotificationChannel(
  'nudges',
  'Nudges from Kevin',
  description: 'Short reminders Kevin sends a few times a day.',
  importance: Importance.high,
);

/// How one nudge with [text] is shown. Secret: the words can come from
/// to-dos or emails, and Android shows "private" words on a locked phone
/// unless the person changed a setting. It shows after the unlock.
AndroidNotificationDetails nudgeDetails(String text) =>
    AndroidNotificationDetails(
      _channel.id,
      _channel.name,
      channelDescription: _channel.description,
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.secret,
      // His shape in the status bar; coral where Android shows a colour
      // next to it.
      icon: '@drawable/ic_stat_kevin',
      color: const Color(0xFFF0603F),
      styleInformation: BigTextStyleInformation(text),
    );

/// The ntfy server lives next to the chat: "kevin.x" -> "ntfy.x".
String ntfyAddress(String chatBase) {
  final u = Uri.parse(chatBase);
  final labels = u.host.split('.');
  if (labels.length < 2) return chatBase;
  labels[0] = 'ntfy';
  return u
      .replace(host: labels.join('.'), path: '')
      .toString()
      .replaceAll(RegExp(r'/+$'), '');
}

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
  const Nudge(this.id, this.time, this.title, this.text);
  final String id, title, text;
  final int time;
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

final _shown = FlutterLocalNotificationsPlugin();

Future<void> _initNotifications() async {
  await _shown.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@drawable/ic_stat_kevin'),
    ),
  );
  await _shown
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.createNotificationChannel(_channel);
}

/// Shows what is new on this person's topic. Returns how many were shown.
Future<int> checkNudges() async {
  if (await Store.nudgesOff()) return 0;
  final server = await Store.server();
  final login = PushLogin.from(await Store.pushLogin());
  if (server == null || login == null) return 0;
  final seen = await Store.pushSeen();
  final since = sinceFor(seen, login.topic);
  final uri = Uri.parse('${ntfyAddress(server)}/${login.topic}/json')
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
    final news = parsePoll(body);
    if (news.isEmpty) return 0;
    await _initNotifications();
    for (final n in news) {
      await _shown.show(
        id: n.id.hashCode & 0x7fffffff,
        title: n.title,
        body: n.text,
        notificationDetails: NotificationDetails(android: nudgeDetails(n.text)),
      );
    }
    await Store.setPushSeen(markSeen(seen, login.topic, news.last.id));
    return news.length;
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
      await checkNudges();
    } catch (_) {
      // Away from home, server busy: the next check tries again.
    }
    return true;
  });
}

bool get _inTest => Platform.environment.containsKey('FLUTTER_TEST');

/// After sign-in: get this person's topic, ask may-we-notify, start the
/// background check, and check once now. Every part may fail quietly; the
/// app works the same without nudges.
Future<void> startNudges(Api api) async {
  if (_inTest || !Platform.isAndroid) return;
  if (await Store.nudgesOff()) return;
  try {
    final login = PushLogin.from(await api.pushLogin());
    if (login == null) return;
    // A sign-out or "nudges off" during that call wins.
    if (!await nudgesStillWanted(api)) return;
    await Store.setPushLogin(login.toJson());
    await _initNotifications();
    await _shown
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    await Workmanager().initialize(nudgeTask);
    await Workmanager().registerPeriodicTask(
      _task,
      _task,
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(networkType: NetworkType.connected),
    );
    await checkNudges();
  } catch (_) {
    // No topic for this account, or no network: no phone nudges for now.
  }
}

/// After sign-out: stop listening and forget the topic login. Which nudges
/// were shown is kept: the same person signing in again must not get them
/// all a second time.
Future<void> stopNudges() async {
  if (_inTest || !Platform.isAndroid) return;
  try {
    await Workmanager().cancelByUniqueName(_task);
  } catch (_) {}
  await Store.setPushLogin(null);
}

/// True while this account is signed in and wants nudges on this phone.
Future<bool> nudgesStillWanted(Api api) async =>
    api.hasLogin && !await Store.nudgesOff();

/// The switch on the settings page: nudges on this phone, or none. Off
/// stops the background check; on starts it again like after a sign-in.
Future<void> setNudgesOn(Api api, bool on) async {
  await Store.setNudgesOff(!on);
  if (on) return startNudges(api);
  if (_inTest || !Platform.isAndroid) return;
  try {
    await Workmanager().cancelByUniqueName(_task);
  } catch (_) {}
}

/// Where to start reading [topic]: after the last nudge shown from it. The
/// first time this phone listens to it: what ntfy still keeps (12 hours), so
/// a nudge sent before the phone started to listen is not lost.
String sinceFor(Map<String, String> seen, String topic) => seen[topic] ?? '12h';

/// [seen] with [id] as the last nudge shown from [topic].
Map<String, String> markSeen(
  Map<String, String> seen,
  String topic,
  String id,
) => {...seen, topic: id};
