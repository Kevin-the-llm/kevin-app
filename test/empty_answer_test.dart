// An answer with nothing in it: the bubble must say so, not stay empty.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:material_ui/material_ui.dart';

import 'screens_test.dart' show FakeApi, app;

Message _answer({List<String> tools = const []}) => Message(
  id: 'm2',
  fromUser: false,
  text: '',
  tools: tools,
  pictures: const [],
  failed: false,
);

/// The server takes a while to say if Kevin still writes.
class SlowReplyingApi extends FakeApi {
  final replyingGate = Completer<void>();

  @override
  Future<bool> replying(String id) async {
    await replyingGate.future;
    return false;
  }
}

void main() {
  setUp(() => KevinAvatar.live = false);

  Future<void> openChat(WidgetTester t, FakeApi api) async {
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    // An empty last answer is read again, 3 times, 2 seconds apart.
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(seconds: 2));
    }
  }

  testWidgets('an empty answer says that Kevin could not answer', (t) async {
    final api = FakeApi();
    api.store['c1'] = [api.store['c1']!.first, _answer()];
    await openChat(t, api);
    await t.pumpAndSettle();
    expect(find.text('Kevin could not answer.'), findsOneWidget);
  });

  testWidgets('an answer Kevin still writes is not called a failure', (
    t,
  ) async {
    final api = FakeApi()..busyReads = 1000;
    api.store['c1'] = [api.store['c1']!.first, _answer()];
    await openChat(t, api);
    expect(find.text('Kevin could not answer.'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1)); // timers of the open chat
  });

  testWidgets('while the app asks if Kevin still writes, it says nothing yet', (
    t,
  ) async {
    final api = SlowReplyingApi();
    api.store['c1'] = [api.store['c1']!.first, _answer()];
    await openChat(t, api);
    expect(find.text('Kevin could not answer.'), findsNothing);
    api.replyingGate.complete();
    await t.pumpAndSettle();
    expect(find.text('Kevin could not answer.'), findsOneWidget);
  });

  testWidgets('an answer that only used a tool is not called a failure', (
    t,
  ) async {
    final api = FakeApi();
    api.store['c1'] = [
      api.store['c1']!.first,
      _answer(tools: const ['home']),
    ];
    await openChat(t, api);
    await t.pumpAndSettle();
    expect(find.text('Used: home'), findsOneWidget);
    expect(find.text('Kevin could not answer.'), findsNothing);
  });
}
