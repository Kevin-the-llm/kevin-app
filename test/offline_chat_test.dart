// The chat when home can't be reached: offline Kevin answers, and his chats
// stay on the phone.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/day_copy.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:kevin/music.dart';
import 'package:kevin/offline_chats.dart';
import 'package:kevin/offline_kevin.dart';
import 'package:kevin/settings.dart';
import 'package:kevin/store.dart';
import 'package:material_ui/material_ui.dart';

import 'screens_test.dart' show FakeApi, app;
import 'store_upgrade_test.dart' show useSecureBox;

/// The chat server, which can be out of reach.
class FakeHome extends FakeApi {
  bool isThere = false;

  @override
  Future<bool> reachable() async {
    if (!isThere) throw const SocketException('no network');
    return true;
  }
}

/// The model on the phone. It says [pieces], then ends when [end] does.
class FakeModel {
  FakeModel(this.t, {this.state = 'ready'});
  final WidgetTester t;
  final String state;
  var pieces = ['About ', 'seven minutes.'];
  bool isWhole = true;
  Completer<void>? end;
  final questions = <Map<Object?, Object?>>[];
  int cancels = 0;

  static const _channel = MethodChannel(
    'io.github.kevin_the_llm.kevin/offline_model',
  );

  void plugIn() {
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, _answer);
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  }

  Future<Object?> _answer(MethodCall call) async {
    switch (call.method) {
      case 'status':
        return {'state': state};
      case 'cancelAnswer':
        cancels++;
      case 'answer':
        questions.add(call.arguments as Map<Object?, Object?>);
        for (final piece in pieces) {
          await _say(piece);
        }
        await end?.future;
        return isWhole;
    }
    return null;
  }

  Future<void> _say(String piece) =>
      t.binding.defaultBinaryMessenger.handlePlatformMessage(
        _channel.name,
        _channel.codec.encodeMethodCall(MethodCall('piece', piece)),
        (_) {},
      );
}

Future<void> ask(WidgetTester t, String words) async {
  await t.enterText(find.byType(TextField), words);
  await t.pump();
  await t.tap(find.byTooltip('Send'));
  await settle(t);
}

/// Kevin always moves a bit, so pumpAndSettle would never end.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

Widget chat(Api api, {Conversation? conversation}) =>
    app(ChatScreen(api: api, conversation: conversation, onSignedOut: () {}));

Message said(String text, {required bool fromUser, bool failed = false}) =>
    Message(
      id: text,
      fromUser: fromUser,
      text: text,
      tools: const [],
      pictures: const [],
      failed: failed,
    );

void main() {
  setUp(() {
    KevinAvatar.live = false;
    ChatScreen.drafts.clear();
    ChatScreen.askEvery = const Duration(milliseconds: 1);
    // With the microphone off, the round button is always "Send".
    phoneParts.value = const PhoneParts(mic: false, camera: true);
  });
  tearDown(() => phoneParts.value = PhoneParts.all);

  testWidgets('offline Kevin answers when home is out of reach', (t) async {
    useSecureBox();
    final model = FakeModel(t)..plugIn();
    final home = FakeHome();
    await t.pumpWidget(chat(home));
    await ask(t, 'How long do I boil an egg?');

    expect(find.text('About seven minutes.'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(home.sent, isEmpty);
    expect(model.questions.single['question'], 'How long do I boil an egg?');
    expect(
      (await offlineChats()).single.turns.single.answer,
      'About seven minutes.',
    );
  });

  testWidgets('a timer is set in the clock app, without the model', (t) async {
    useSecureBox();
    final steps = <MusicStep>[];
    final realRunMusic = runMusic;
    addTearDown(() => runMusic = realRunMusic);
    runMusic = (step) async {
      steps.add(step);
      return null;
    };
    final model = FakeModel(t)..plugIn();
    final home = FakeHome();
    await t.pumpWidget(chat(home));
    await ask(t, 'Set a timer for 5 minutes');

    expect(steps.single.action, 'timer');
    expect(steps.single.mode, '300');
    expect(find.textContaining('now has a timer of 5 minutes'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(model.questions, isEmpty);
    expect(home.sent, isEmpty);
  });

  testWidgets('the day comes from the copy, and the model never gets it', (
    t,
  ) async {
    useSecureBox();
    final today = DateTime.now();
    final copy = DayCopy(
      savedAt: today,
      events: const [],
      tasks: const [DayTask(title: 'Buy bread')],
      reminders: const [],
    );
    await Store.setDayCopy(jsonEncode(copy));
    final model = FakeModel(t)..plugIn();
    final home = FakeHome();
    await t.pumpWidget(chat(home));
    await ask(t, 'What are my tasks?');
    expect(find.textContaining('Buy bread'), findsOneWidget);
    expect(model.questions, isEmpty);

    await ask(t, 'How long do I boil an egg?');
    expect(model.questions.single['history'], isEmpty);
    expect(home.sent, isEmpty);
  });

  testWidgets('a timer that was not set is not called set', (t) async {
    useSecureBox();
    final realRunMusic = runMusic;
    addTearDown(() => runMusic = realRunMusic);
    runMusic = (step) async => 'A clock app is not on this device.';
    FakeModel(t).plugIn();
    await t.pumpWidget(chat(FakeHome()));
    await ask(t, 'Set a timer for 5 minutes');
    expect(find.text('A clock app is not on this device.'), findsOneWidget);
    expect(find.textContaining('now has a timer'), findsNothing);
  });

  testWidgets('his words show while he still writes', (t) async {
    useSecureBox();
    final model = FakeModel(t)
      ..plugIn()
      ..pieces = ['About ']
      ..end = Completer();
    await t.pumpWidget(chat(FakeHome()));
    await ask(t, 'How long do I boil an egg?');
    expect(find.textContaining('About'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    expect(model.cancels, 1, reason: 'nobody waits for the answer any more');
    model.end!.complete();
    await t.pump();
    expect(await offlineChats(), isEmpty);
  });

  testWidgets('home answers when it is there', (t) async {
    useSecureBox();
    final model = FakeModel(t)..plugIn();
    final home = FakeHome()..isThere = true;
    await t.pumpWidget(chat(home));
    await ask(t, 'Hello');
    expect(home.sent.single.$1, 'Hello');
    expect(model.questions, isEmpty);
  });

  testWidgets('without the model, a message goes home as before', (t) async {
    useSecureBox();
    final model = FakeModel(t, state: 'off')..plugIn();
    final home = FakeHome();
    await t.pumpWidget(chat(home));
    await ask(t, 'Hello');
    expect(home.sent.single.$1, 'Hello');
    expect(model.questions, isEmpty);
  });

  testWidgets('an answer that broke off is not kept, and the words are back', (
    t,
  ) async {
    useSecureBox();
    FakeModel(t)
      ..plugIn()
      ..isWhole = false;
    await t.pumpWidget(chat(FakeHome()));
    await ask(t, 'Hello');
    expect(find.textContaining('could not answer. Try again.'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Hello'), findsOneWidget);
    expect(await offlineChats(), isEmpty);
  });

  testWidgets('back home, the server is not told of offline messages', (
    t,
  ) async {
    useSecureBox();
    FakeModel(t).plugIn();
    final home = FakeHome();
    await t.pumpWidget(chat(home, conversation: home.chats.first));
    await settle(t);
    await ask(t, 'How long do I boil an egg?');
    home.isThere = true;
    await ask(t, 'Thanks');
    expect(home.sent.single.$3, 'm2');
    expect(find.text('About seven minutes.'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('the Offline list opens a chat again', (t) async {
    useSecureBox();
    await saveOfflineChat(
      OfflineChat([
        OfflineTurn(
          question: 'How long do I boil an egg?',
          answer: 'About seven minutes.',
          askedAt: DateTime(2026, 12, 30, 21),
        ),
      ]),
    );
    await t.pumpWidget(app(ChatsScreen(api: FakeHome(), onSignedOut: () {})));
    await settle(t);
    await t.tap(find.text('Offline'));
    await settle(t);
    await t.tap(find.text('How long do I boil an egg?'));
    await settle(t);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('About seven minutes.'), findsOneWidget);
  });

  testWidgets('a longer chat takes the place of its shorter self', (t) async {
    useSecureBox();
    final first = OfflineTurn(
      question: 'One',
      answer: '1',
      askedAt: DateTime(2026, 12, 30, 21),
    );
    final second = OfflineTurn(
      question: 'Two',
      answer: '2',
      askedAt: DateTime(2026, 12, 30, 22),
    );
    await saveOfflineChat(OfflineChat([first]));
    await saveOfflineChat(OfflineChat([first, second]));
    expect((await offlineChats()).single.turns, hasLength(2));

    await forgetOfflineChats();
    expect(await offlineChats(), isEmpty);
  });

  test('an offline turn stays where it was asked', () {
    final turn = OfflineTurn(
      question: 'offline?',
      answer: 'yes',
      askedAt: DateTime(2026),
      afterId: 'a',
    );
    final saved = [said('a', fromUser: false), said('b', fromUser: true)];
    final texts = [
      for (final message in withOfflineTurns(saved, [turn])) message.text,
    ];
    expect(texts, ['a', 'offline?', 'yes', 'b']);
  });

  test('the model gets only the end of a chat, from a question on', () {
    final messages = [
      for (var i = 0; i < 10; i++) said('$i', fromUser: i.isEven),
      said('broken', fromUser: false, failed: true),
      said('last question', fromUser: true),
    ];
    final texts = [
      for (final message in offlineHistory(messages)) message.text,
    ];
    expect(texts, ['6', '7', '8', '9', 'last question']);
    expect(offlineHistory([said('x' * 4000, fromUser: true)]), isEmpty);
  });

  test('the model is not told that the app does things for him', () {
    // He repeats it, and then sounds like a helper of another app.
    final instruction = offlineInstruction(DateTime(2026, 12, 30, 21, 5));
    expect(instruction, isNot(contains('the app ')));
    expect(instruction, isNot(contains('The app ')));
  });

  test('the model is told the day and the time', () {
    expect(
      offlineInstruction(DateTime(2026, 12, 30, 21, 5)),
      endsWith('It is Wednesday, 2026-12-30, 21:05.'),
    );
  });
}
