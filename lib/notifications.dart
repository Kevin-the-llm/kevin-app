// The phone's notifications: what nudges.dart and reminders.dart share.
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

final phoneNotifications = FlutterLocalNotificationsPlugin();

AndroidFlutterLocalNotificationsPlugin? androidNotifications() =>
    phoneNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

/// Must run before a notification on [channel] is shown or set.
Future<void> prepareNotifications(AndroidNotificationChannel channel) async {
  await phoneNotifications.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@drawable/ic_stat_kevin'),
    ),
  );
  await androidNotifications()?.createNotificationChannel(channel);
}

/// How a notification with [text] is shown. Secret: the words can come from
/// to-dos or emails, and Android shows "private" words on a locked phone
/// unless the person changed a setting. It shows after the unlock.
AndroidNotificationDetails kevinNotification(
  AndroidNotificationChannel channel,
  String text,
) => AndroidNotificationDetails(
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
  styleInformation: BigTextStyleInformation(text),
);
