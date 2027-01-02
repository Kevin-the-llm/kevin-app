// The phone's notifications: what nudges.dart, reminders.dart and
// memory_questions.dart share.
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'found_in.dart';

final phoneNotifications = FlutterLocalNotificationsPlugin();

AndroidFlutterLocalNotificationsPlugin? androidNotifications() =>
    phoneNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

/// Must run before a notification on [channel] is shown or set. [onButton]
/// runs without a screen when the person taps a button in a notification.
Future<void> prepareNotifications(
  AndroidNotificationChannel channel, {
  DidReceiveBackgroundNotificationResponseCallback? onButton,
}) async {
  await phoneNotifications.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@drawable/ic_stat_kevin'),
    ),
    onDidReceiveNotificationResponse: _openSource,
    onDidReceiveBackgroundNotificationResponse: onButton,
  );
  await androidNotifications()?.createNotificationChannel(channel);
}

bool _hasLookedAtStart = false;

/// Opens the source of the notification that started the app, if one did.
/// Android keeps naming it, so only the first call looks.
Future<void> openSourceOfStart() async {
  if (_hasLookedAtStart) return;
  _hasLookedAtStart = true;
  final start = await phoneNotifications.getNotificationAppLaunchDetails();
  final tapped = start?.notificationResponse;
  if (start?.didNotificationLaunchApp == true && tapped != null) {
    await _openSource(tapped);
  }
}

/// A tap on a notification opens what Kevin read. The payload of a question
/// is a name and not a link, so there the app just opens.
Future<void> _openSource(NotificationResponse tapped) async {
  await openFound(tapped.payload);
}

/// How a notification with [text] is shown. Secret: the words can come from
/// to-dos or emails, and Android shows "private" words on a locked phone
/// unless the person changed a setting. It shows after the unlock.
AndroidNotificationDetails kevinNotification(
  AndroidNotificationChannel channel,
  String text, {
  List<AndroidNotificationAction>? buttons,
}) => AndroidNotificationDetails(
  channel.id,
  channel.name,
  channelDescription: channel.description,
  importance: Importance.high,
  priority: Priority.high,
  visibility: NotificationVisibility.secret,
  // His shape in the status bar; coral where Android shows a colour
  // next to it.
  icon: '@drawable/ic_stat_kevin',
  color: const Color(0xFFF0603F),
  actions: buttons,
  styleInformation: BigTextStyleInformation(text),
);
