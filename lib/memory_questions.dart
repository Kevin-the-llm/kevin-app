// "Should I remember this?" as a phone notification, with Yes and No.
//
// The server decides what is important enough to ask, and keeps each question
// until it is answered. So nothing is lost when the app is removed: a new
// install asks again. The background check (nudges.dart) runs this, about
// every 15 minutes. The home screen shows the same questions as cards.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';

import 'api.dart';
import 'found_in.dart';
import 'home_ca.dart';
import 'notifications.dart';
import 'reminders.dart' show notificationId;
import 'shared_login.dart';
import 'store.dart';
import 'task_questions.dart' show answerTaskButton, noToTask, yesToTask;

const _channel = AndroidNotificationChannel(
  'memories',
  'Memories to check',
  description: 'Kevin asks if he should remember something important.',
  importance: Importance.high,
);

const _yes = 'remember';
const _no = 'forget';
const _answers = {_yes, _no, yesToTask, noToTask};

const _buttons = [
  AndroidNotificationAction(_yes, 'Yes'),
  AndroidNotificationAction(_no, 'No'),
];

/// What to do with the questions the server lists.
class QuestionPlan {
  /// Not asked on this phone yet.
  final toAsk = <SavedMemory>[];

  /// Names of the ones answered in the app or on another phone.
  final toCancel = <String>[];
}

/// Compares the server's [memories] with the names this phone has [asked].
QuestionPlan planQuestions(List<SavedMemory> memories, Set<String> asked) {
  final plan = QuestionPlan();
  final waiting = <String>{};
  for (final memory in memories) {
    if (!memory.waits) continue;
    waiting.add(memory.name);
    if (!asked.contains(memory.name)) plan.toAsk.add(memory);
  }
  plan.toCancel.addAll(asked.difference(waiting));
  return plan;
}

bool get _canAsk =>
    Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST');

/// Shows a notification for each new question, and takes back the answered ones.
Future<void> askAboutMemories(Api api) async {
  if (!_canAsk || await Store.nudgesOff()) return;
  final List<SavedMemory> memories;
  try {
    memories = await api.memories();
  } catch (_) {
    // No network, or a server without memories: the next check asks.
    return;
  }
  await Store.alone(() => _showQuestions(memories));
}

Future<void> _showQuestions(List<SavedMemory> memories) async {
  // A sign-out or "nudges off" while the server answered wins.
  final api = await savedApi();
  if (api == null || !api.hasLogin || await Store.nudgesOff()) return;
  final asked = await Store.askedMemories();
  final plan = planQuestions(memories, asked);
  for (final name in plan.toCancel) {
    await phoneNotifications.cancel(id: notificationId(name));
    asked.remove(name);
  }
  if (plan.toAsk.isNotEmpty) {
    await prepareNotifications(_channel, onButton: answerFromNotification);
  }
  for (final memory in plan.toAsk) {
    await phoneNotifications.show(
      id: notificationId(memory.name),
      title: 'Should I remember this?',
      body: withSource(memory.content, memory.source),
      notificationDetails: questionDetails(
        withSource(memory.content, memory.source),
      ),
      payload: memory.name,
    );
    asked.add(memory.name);
  }
  await Store.setAskedMemories(asked);
}

/// How the question about [content] is shown.
NotificationDetails questionDetails(String content) => NotificationDetails(
  android: kevinNotification(_channel, content, buttons: _buttons),
);

/// Runs when the person taps Yes or No under a memory or a found task, also
/// when the app is closed. The phone keeps one such function for the whole app.
@pragma('vm:entry-point')
Future<void> answerFromNotification(NotificationResponse response) async {
  final name = response.payload;
  final button = response.actionId;
  if (name == null || !_answers.contains(button)) return;
  try {
    WidgetsFlutterBinding.ensureInitialized();
    await Store.prepare();
    await loadHomeCa();
    sharedLogin = SharedLogin();
    final api = await savedApi();
    if (api == null) return;
    if (button == yesToTask || button == noToTask) {
      await answerTaskButton(api, name, keep: button == yesToTask);
    } else {
      await sendAnswer(api, name, keep: button == _yes);
    }
  } catch (_) {
    // The question still waits on the server, so it is asked again.
  }
}

/// Sends the person's answer to the server.
Future<void> sendAnswer(Api api, String name, {required bool keep}) async {
  // First, because Android may stop the app at any moment: a question whose
  // answer did not arrive must be asked again.
  await Store.alone(() async {
    final asked = await Store.askedMemories();
    await Store.setAskedMemories(asked..remove(name));
  });
  await api.answerMemory(name, keep);
}

/// Takes back the notification of a question that was answered in the app.
Future<void> closeQuestion(String name) async {
  if (!_canAsk) return;
  await phoneNotifications.cancel(id: notificationId(name));
}

/// Takes back every question: after a sign-out, or when the person turned
/// Kevin's notifications off.
Future<void> forgetQuestions() async {
  if (!_canAsk) return;
  await Store.alone(() async {
    for (final name in await Store.askedMemories()) {
      await phoneNotifications.cancel(id: notificationId(name));
    }
    await Store.setAskedMemories({});
  });
}
