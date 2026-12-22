// Words that never reached the server stay on the phone, ready to send again.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:kevin/music.dart';
import 'package:kevin/voice.dart';
import 'package:material_ui/material_ui.dart';

import 'screens_test.dart' show FakeApi, QuietSpeaker, app;

/// A phone with no network until [online] is true.
class NoNetworkApi extends FakeApi {
  bool online = false;

  /// When set, a send waits for it before it fails.
  Completer<void>? sendGate;

  @override
  Future<String> send(
    String text, {
    String? conversationId,
    String? parentMessageId,
    bool spoken = false,
    bool locked = false,
    List<Map<String, dynamic>>? files,
  }) async {
    await sendGate?.future;
    if (!online) throw const SocketException('no network');
    return super.send(
      text,
      conversationId: conversationId,
      parentMessageId: parentMessageId,
      spoken: spoken,
      locked: locked,
      files: files,
    );
  }
}

/// Kevin answers, but his voice cannot be fetched.
class NoSoundApi extends FakeApi {
  @override
  Future<Uint8List> say(String text, {String? voice}) async =>
      throw const SocketException('no sound');
}

String wordsInBox(WidgetTester t) =>
    t.widget<TextField>(find.byType(TextField)).controller!.text;

void main() {
  setUp(() {
    KevinAvatar.live = false;
    ChatScreen.drafts.clear();
  });

  Future<void> openChat(WidgetTester t, FakeApi api) async {
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('a message that cannot be sent goes back in the box', (t) async {
    final api = NoNetworkApi();
    await openChat(t, api);
    await t.enterText(find.byType(TextField), 'Buy milk');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(find.text('The app cannot reach the server.'), findsOneWidget);
    expect(wordsInBox(t), 'Buy milk');

    api.online = true;
    await t.tap(find.byTooltip('Send'));
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(api.sent.single.$1, 'Buy milk');
    expect(wordsInBox(t), isEmpty);
  });

  testWidgets('words typed while a message fails are kept too', (t) async {
    final api = NoNetworkApi()..sendGate = Completer<void>();
    await openChat(t, api);
    await t.enterText(find.byType(TextField), 'Buy milk');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump();
    await t.enterText(find.byType(TextField), 'and bread');
    api.sendGate!.complete();
    await t.pumpAndSettle();
    expect(wordsInBox(t), 'Buy milk\nand bread');
  });

  testWidgets('a message the server took does not come back', (t) async {
    final api = NoNetworkApi()..online = true;
    api.failReplies = true;
    await openChat(t, api);
    await t.enterText(find.byType(TextField), 'Buy milk');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(api.sent, hasLength(1));
    expect(wordsInBox(t), isEmpty);
  });

  void usePanelFakes() {
    VoiceScreen.device = QuietSpeaker.new;
    VoiceScreen.quiet = const Duration(hours: 1);
    VoiceScreen.askEvery = const Duration(milliseconds: 10);
    final realPhoneLocked = phoneLocked;
    phoneLocked = () async => false;
    addTearDown(() {
      VoiceScreen.device = PhoneVoice.new;
      VoiceScreen.quiet = const Duration(seconds: 12);
      VoiceScreen.askEvery = const Duration(milliseconds: 700);
      phoneLocked = realPhoneLocked;
    });
  }

  /// Types [question] in the assistant panel and sends it.
  Future<void> askPanel(WidgetTester t, FakeApi api, String question) async {
    await t.pumpWidget(
      app(VoiceScreen(api: api, panel: true, onSignedOut: () {})),
    );
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byType(TextField));
    await t.pump();
    await t.enterText(find.byType(TextField), question);
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('a question the panel already answered does not come back', (
    t,
  ) async {
    usePanelFakes();
    final api = NoSoundApi();
    api.quickAnswers['Lights on'] = const QuickAnswer('Done.', 'home');
    await askPanel(t, api, 'Lights on');
    expect(find.text('I could not reach the server.'), findsOneWidget);
    expect(wordsInBox(t), isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the assistant panel keeps a question it could not send', (
    t,
  ) async {
    usePanelFakes();
    await askPanel(t, NoNetworkApi(), 'What time is it?');
    expect(find.text('I could not reach the server.'), findsOneWidget);
    expect(wordsInBox(t), 'What time is it?');
    expect(find.byTooltip('Send'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
