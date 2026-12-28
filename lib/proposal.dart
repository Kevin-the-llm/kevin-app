// Something Kevin wants to do in this person's calendar or mail.
//
// The chat holds only its id. What it is about comes from the errand server,
// with the person's login, so no text in a chat can fake one.
import 'dart:convert';

import 'package:flutter/foundation.dart';

/// The chat tools that give one.
const proposalTools = {
  'add_event',
  'move_event',
  'delete_event',
  'write_email',
  'reply_email',
};

/// Goes up when a proposal changed, so the cards on the screen load again.
final proposalChanges = ValueNotifier<int>(0);

class Proposal {
  const Proposal({
    required this.id,
    required this.kind,
    required this.state,
    required this.content,
    required this.result,
  });
  final String id;

  /// "event_add", "event_move", "event_delete", "email_new" or "email_reply".
  final String kind;
  final String state; // "open", "doing", "done", "undone", "failed", ...
  final Map<String, dynamic> content;
  final Map<String, dynamic> result;

  /// False for a kind that a newer server knows and this app does not.
  bool get canShow => kind == 'event_add' || isEventChange || isEmail;

  /// True for a move or a delete.
  bool get isEventChange => kind == 'event_move' || kind == 'event_delete';

  /// True for an email. It always waits for a tap on Send.
  bool get isEmail => kind == 'email_new' || kind == 'email_reply';

  /// Null when a part is missing.
  static Proposal? from(dynamic json) {
    if (json is! Map) return null;
    final id = json['id'], kind = json['kind'], state = json['state'];
    final content = json['content'], result = json['result'];
    if (id is! String || kind is! String || state is! String) return null;
    if (content is! Map<String, dynamic>) return null;
    return Proposal(
      id: id,
      kind: kind,
      state: state,
      content: content,
      result: result is Map<String, dynamic> ? result : const {},
    );
  }
}

final _proposalId = RegExp(r'^[0-9a-f-]{36}$');

/// The id in a tool's answer: {"device":"proposal","id":"..."} on line one.
String? proposalId(String toolAnswer) {
  try {
    final form = jsonDecode(toolAnswer.split('\n').first);
    if (form is! Map || form['device'] != 'proposal') return null;
    final id = form['id'];
    if (id is! String || !_proposalId.hasMatch(id)) return null;
    return id;
  } on FormatException {
    return null;
  }
}
