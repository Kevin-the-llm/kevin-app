import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/demo_api.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:material_ui/material_ui.dart';

import 'screens_test.dart' show app;
import 'store_upgrade_test.dart' show useSecureBox;

void main() {
  // Kevin moves for ever; in tests he is a picture.
  setUpAll(() => KevinAvatar.live = false);

  testWidgets('the server address screen opens the demo', (t) async {
    useSecureBox();
    await t.pumpWidget(app(const Gate()));
    await t.pumpAndSettle();
    expect(find.text('Server address'), findsOneWidget);

    await t.tap(find.text('No server yet? Try the demo'));
    await t.pumpAndSettle();
    expect(find.text('Server address'), findsNothing);
    expect(find.textContaining('library.example.com'), findsOneWidget);
  });

  testWidgets('a sign-out that comes after the app closed does nothing', (
    t,
  ) async {
    useSecureBox();
    await t.pumpWidget(app(const Gate()));
    await t.pumpAndSettle();
    await t.tap(find.text('No server yet? Try the demo'));
    await t.pumpAndSettle();
    final home = t.widget<HomeScreen>(find.byType(HomeScreen));

    await t.pumpWidget(const SizedBox());
    expect(home.onSignedOut, returnsNormally);
  });

  test('a message in the demo gets the demo reply in a new chat', () async {
    final demo = DemoApi();
    final chatId = await demo.send('Hello Kevin');
    final messages = await demo.messages(chatId);
    expect(messages.first.text, 'Hello Kevin');
    expect(messages.last.text, demoReply);
    final chats = await demo.conversations();
    expect(chats.first.title, 'Hello Kevin');
  });

  test('signing out of the demo ends its login', () async {
    final demo = DemoApi();
    expect(demo.hasLogin, isTrue);
    await demo.logout();
    expect(demo.hasLogin, isFalse);
  });

  test('the demo voice is a valid WAV header', () {
    final wav = silentWav();
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    expect(wav.length, 44 + 8000);
  });
}
