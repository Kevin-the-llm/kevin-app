// A draft in the box when a chat opens: the round button must be "send".
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';

import 'screens_test.dart' show FakeApi, app;

void main() {
  testWidgets('a chat that opens with a draft shows Send, not the microphone', (
    t,
  ) async {
    KevinAvatar.live = false;
    final api = FakeApi();
    final chat = api.chats.first;
    ChatScreen.drafts[chat.id] = 'half a question';
    addTearDown(ChatScreen.drafts.clear);

    await t.pumpWidget(
      app(ChatScreen(api: api, conversation: chat, onSignedOut: () {})),
    );
    await t.pumpAndSettle();

    expect(find.text('half a question'), findsOneWidget);
    expect(find.byTooltip('Talk with Kevin'), findsNothing);
    await t.tap(find.byTooltip('Send'));
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(api.sent.single.$1, 'half a question');
  });
}
