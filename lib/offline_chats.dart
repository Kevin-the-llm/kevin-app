// The chats with offline Kevin. They stay on this phone, sealed like the
// login, and the server never gets them. Signing out deletes them.
import 'dart:convert';

import 'api.dart';
import 'store.dart';

/// A question to offline Kevin, and his answer.
class OfflineTurn {
  OfflineTurn({
    required this.question,
    required this.answer,
    required this.askedAt,
    this.afterId,
    this.isAboutDay = false,
  });
  final String question;
  final String answer;
  final DateTime askedAt;

  /// The server's message that this came after. Null at the start of a chat,
  /// and in a chat that was opened again.
  final String? afterId;

  /// True for an answer from the copy of the day. The model never gets it, so
  /// it can't retell a time wrong.
  final bool isAboutDay;

  List<Message> get messages => [
    _message('question', question, fromUser: true),
    _message('answer', answer, fromUser: false),
  ];

  Message _message(String part, String text, {required bool fromUser}) =>
      Message(
        id: 'offline-$part-${askedAt.microsecondsSinceEpoch}',
        fromUser: fromUser,
        text: text,
        tools: const [],
        pictures: const [],
        failed: false,
        isOffline: true,
      );

  Map<String, dynamic> toJson() => {
    'question': question,
    'answer': answer,
    'asked_at': askedAt.toIso8601String(),
    'about_day': isAboutDay,
  };

  static OfflineTurn fromJson(Map<String, dynamic> json) => OfflineTurn(
    question: json['question'] as String,
    answer: json['answer'] as String,
    askedAt: DateTime.parse(json['asked_at'] as String),
    isAboutDay: json['about_day'] == true,
  );
}

class OfflineChat {
  const OfflineChat(this.turns);

  /// Never empty: a chat starts with its first answer.
  final List<OfflineTurn> turns;

  /// The time of the first question. No two chats have the same.
  DateTime get startedAt => turns.first.askedAt;
  String get title => turns.first.question;

  static OfflineChat fromJson(List<dynamic> json) => OfflineChat([
    for (final turn in json) OfflineTurn.fromJson(turn as Map<String, dynamic>),
  ]);
}

/// Older ones are forgotten, so the phone's storage stays quick.
const _mostChats = 30;

/// The chats, newest first.
Future<List<OfflineChat>> offlineChats() async {
  final saved = await Store.offlineChats();
  if (saved == null) return [];
  final chats = jsonDecode(saved) as List;
  return [for (final chat in chats) OfflineChat.fromJson(chat as List)];
}

/// Saves [chat] as the newest one, in place of its shorter self.
Future<void> saveOfflineChat(OfflineChat chat) async {
  final chats = [chat];
  for (final other in await offlineChats()) {
    if (other.startedAt != chat.startedAt) chats.add(other);
  }
  final json = [for (final kept in chats.take(_mostChats)) kept.turns];
  await Store.setOfflineChats(jsonEncode(json));
}

Future<void> forgetOfflineChats() => Store.setOfflineChats(null);

/// The server's messages, with each offline turn where it was asked.
List<Message> withOfflineTurns(List<Message> saved, List<OfflineTurn> turns) {
  final savedIds = {for (final message in saved) message.id};
  final all = <Message>[];
  for (final turn in turns) {
    if (!savedIds.contains(turn.afterId)) all.addAll(turn.messages);
  }
  for (final message in saved) {
    all.add(message);
    for (final turn in turns) {
      if (turn.afterId == message.id) all.addAll(turn.messages);
    }
  }
  return all;
}
