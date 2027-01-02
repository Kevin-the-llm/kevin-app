// "Add this task?" as a phone notification, with Yes and No.
//
// Like the questions about memories: the server keeps each one until it is
// answered, the background check (nudges.dart) runs this, and the home screen
// shows the same questions as cards. The buttons are answered in
// memory_questions.dart, because the phone has one place for all buttons.
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'api.dart';
import 'found_in.dart';
import 'found_task.dart';
import 'notifications.dart';
import 'reminders.dart' show notificationId;
import 'shared_login.dart';
import 'store.dart';

const _channel = AndroidNotificationChannel(
  'found-tasks',
  'Tasks to check',
  description: 'Kevin asks if he should add a task that he found.',
  importance: Importance.high,
);

const yesToTask = 'add-task';
const noToTask = 'skip-task';

const _buttons = [
  AndroidNotificationAction(yesToTask, 'Yes'),
  AndroidNotificationAction(noToTask, 'No'),
];

bool get _canAsk =>
    Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST');

/// Shows a notification for each new question, and takes back the answered
/// ones. [onButton] runs when the person taps Yes or No.
Future<void> askAboutTasks(
  Api api, {
  required DidReceiveBackgroundNotificationResponseCallback onButton,
}) async {
  if (!_canAsk || await Store.nudgesOff()) return;
  final List<FoundTask> tasks;
  try {
    tasks = await api.foundTasks();
  } catch (_) {
    // No network, or a server that finds no tasks: the next check asks.
    return;
  }
  await Store.alone(() => _showQuestions(tasks, onButton));
}

Future<void> _showQuestions(
  List<FoundTask> tasks,
  DidReceiveBackgroundNotificationResponseCallback onButton,
) async {
  // A sign-out or "nudges off" while the server answered wins.
  final api = await savedApi();
  if (api == null || !api.hasLogin || await Store.nudgesOff()) return;
  final asked = await Store.askedTasks();
  for (final id in answeredElsewhere(tasks, asked)) {
    await phoneNotifications.cancel(id: notificationId(id));
    asked.remove(id);
  }
  final newTasks = notAskedYet(tasks, asked);
  if (newTasks.isNotEmpty) {
    await prepareNotifications(_channel, onButton: onButton);
  }
  for (final task in newTasks) {
    await phoneNotifications.show(
      id: notificationId(task.id),
      title: 'Add this task?',
      body: withSource(task.title, task.source),
      notificationDetails: taskQuestionDetails(
        withSource(task.title, task.source),
      ),
      payload: task.id,
    );
    asked.add(task.id);
  }
  await Store.setAskedTasks(asked);
}

/// The waiting [tasks] that this phone has not [asked] about.
List<FoundTask> notAskedYet(List<FoundTask> tasks, Set<String> asked) =>
    tasks.where((task) => !asked.contains(task.id)).toList();

/// The ids this phone [asked] about that wait no more.
Set<String> answeredElsewhere(List<FoundTask> tasks, Set<String> asked) {
  final waiting = {for (final task in tasks) task.id};
  return asked.difference(waiting);
}

/// How the question about a task called [title] is shown.
NotificationDetails taskQuestionDetails(String title) => NotificationDetails(
  android: kevinNotification(_channel, title, buttons: _buttons),
);

/// Sends the person's answer to the server.
Future<void> sendTaskAnswer(Api api, String id, {required bool keep}) async {
  // First, because Android may stop the app at any moment: a question whose
  // answer did not arrive must be asked again.
  await Store.alone(() async {
    final asked = await Store.askedTasks();
    await Store.setAskedTasks(asked..remove(id));
  });
  await api.answerFoundTask(id, keep);
}

/// Sends the answer from a button in the notification, which is gone by now.
/// When the server refuses it, the phone says why and does not ask again: the
/// card on the home screen still waits.
Future<void> answerTaskButton(Api api, String id, {required bool keep}) async {
  try {
    await sendTaskAnswer(api, id, keep: keep);
  } on ApiError catch (problem) {
    // It was answered on another phone.
    if (problem.status == 404) return;
    await Store.alone(() async {
      final asked = await Store.askedTasks();
      await Store.setAskedTasks(asked..add(id));
    });
    await _sayWhyNot(id, problem.message);
  }
}

/// Takes the place of the question, so that closing the question closes it too.
Future<void> _sayWhyNot(String id, String why) async {
  if (!_canAsk) return;
  await prepareNotifications(_channel);
  await phoneNotifications.show(
    id: notificationId(id),
    title: 'The task is not added yet',
    body: why,
    notificationDetails: NotificationDetails(
      android: kevinNotification(_channel, why),
    ),
  );
}

/// Takes back the notification of a question that was answered in the app.
Future<void> closeTaskQuestion(String id) async {
  if (!_canAsk) return;
  await phoneNotifications.cancel(id: notificationId(id));
}

/// Takes back every question: after a sign-out, or when the person turned
/// Kevin's notifications off.
Future<void> forgetTaskQuestions() async {
  if (!_canAsk) return;
  await Store.alone(() async {
    for (final id in await Store.askedTasks()) {
      await phoneNotifications.cancel(id: notificationId(id));
    }
    await Store.setAskedTasks({});
  });
}
