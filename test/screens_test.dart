// The screens, driven by a fake server. No network, no phone.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/app_card.dart';
import 'package:kevin/app_card_view.dart';
import 'package:kevin/errands.dart';
import 'package:kevin/home_chats.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/look.dart';
import 'package:kevin/main.dart';
import 'package:kevin/music.dart';
import 'package:kevin/nudges.dart';
import 'package:kevin/document.dart';
import 'package:kevin/photo.dart';
import 'package:kevin/shared.dart';
import 'package:kevin/picture.dart';
import 'package:kevin/proposal.dart';
import 'package:kevin/settings.dart';
import 'package:kevin/store.dart';
import 'package:kevin/today.dart';
import 'package:kevin/video.dart';
import 'package:kevin/voice.dart';

import 'store_upgrade_test.dart' show useSecureBox;

/// Opens the "+" next to the message box and picks [choice].
Future<void> pickFrom(WidgetTester t, String choice) async {
  await t.tap(find.byTooltip('Send Kevin photos or files'));
  await t.pumpAndSettle();
  await t.tap(find.text(choice));
  await t.pumpAndSettle();
}

class FakeApi extends Api {
  FakeApi() : super('https://chat.example', refreshCookie: 'refreshToken=x');

  final chats = <Conversation>[Conversation('c1', 'Dinner ideas', null)];
  final store = <String, List<Message>>{
    'c1': [_msg('m1', true, 'What can I cook?'), _msg('m2', false, 'Soup.')],
  };
  final sent = <(String, String?, String?)>[];
  final sentFiles = <List<Map<String, dynamic>>?>[];
  final photos = <Photo>[];
  bool wrongPassword = false;
  bool expired = false;

  static Message _msg(String id, bool user, String text) => Message(
    id: id,
    fromUser: user,
    text: text,
    tools: const [],
    pictures: const [],
    failed: false,
  );

  @override
  Future<void> login(String email, String password) async {
    if (wrongPassword) throw ApiError(401, 'Wrong email or password.');
    refreshCookie = 'refreshToken=new';
  }

  final homeChats = <Conversation>[];
  final archived = <(String, bool)>[];

  @override
  Future<List<Conversation>> conversations({bool archived = false}) async {
    if (expired) throw SignedOut();
    return archived ? homeChats : chats;
  }

  @override
  Future<void> archive(String conversationId, bool on) async =>
      archived.add((conversationId, on));

  /// The tools Kevin's next answer used ("home" for the house controls).
  List<String> nextTools = const [];

  /// Store cards in Kevin's next answer (find_app).
  List<AppCard> nextApps = const [];

  /// What Kevin's next answer asks of the apps on this phone.
  List<MusicStep> nextMusic = const [];

  int emptyReads = 0; // how many reads show the last reply with no text yet
  int reads = 0;

  /// When true, Kevin's replies come back failed: no text, as LibreChat saves
  /// a model error.
  bool failReplies = false;

  @override
  Future<List<Message>> messages(String id) async {
    reads++;
    final list = store[id] ?? [];
    if (failReplies && list.isNotEmpty && !list.last.fromUser) {
      return [
        ...list.take(list.length - 1),
        Message(
          id: list.last.id,
          fromUser: false,
          text: '',
          tools: const [],
          pictures: const [],
          failed: true,
        ),
      ];
    }
    if (emptyReads > 0 && list.isNotEmpty) {
      emptyReads--;
      return [...list.take(list.length - 1), _msg(list.last.id, false, '')];
    }
    return list;
  }

  /// Asks the quick door does (Api.quick), and what it answers.
  final quickAnswers = <String, QuickAnswer>{};
  final quickAsked = <String>[];
  final quickSaved = <(String, String?, String, String)>[];

  /// When true, saving a quick answer fails (Api.saveQuick gives null).
  bool quickSaveFails = false;

  @override
  Future<QuickAnswer?> quick(String text) async {
    quickAsked.add(text);
    return quickAnswers[text];
  }

  @override
  Future<String?> saveQuick(
    String conversationId, {
    required String? parentMessageId,
    required String ask,
    required QuickAnswer answer,
  }) async {
    if (quickSaveFails) return null;
    quickSaved.add((conversationId, parentMessageId, ask, answer.text));
    final n = quickSaved.length;
    store[conversationId] = [
      ...?store[conversationId],
      _msg('qa$n', true, ask),
      Message(
        id: 'qr$n',
        fromUser: false,
        text: answer.text,
        tools: answer.tools,
        pictures: const [],
        failed: false,
      ),
    ];
    return 'qr$n';
  }

  bool expiredOnSend = false;
  final spokenSent = <String>[];
  final heardQueue = <String>[];
  final saidOutLoud = <String>[];

  /// When set, the hearing waits for it: an answer that comes back late.
  Completer<void>? holdHeard;

  @override
  Future<String> hear(Uint8List wav) async {
    final hold = holdHeard;
    if (hold != null) await hold.future;
    return heardQueue.isEmpty ? '' : heardQueue.removeAt(0);
  }

  final voicesSaid = <String?>[];

  /// When set, say() waits for it, like a voice Kevin has not used yet.
  Completer<void>? sayWaits;
  VoiceChoice picked = const VoiceChoice('en_US-hfc_female-medium', [
    KevinVoice(
      'en_US-hfc_female-medium',
      "Female, clear (Kevin's first voice)",
    ),
    KevinVoice('en_US-hfc_male-medium', 'Male'),
    KevinVoice('en_US-amy-medium', 'Female, bright'),
    KevinVoice('en_US-ryan-medium', 'Male, calm'),
  ]);
  @override
  Future<VoiceChoice> voiceChoice() async => picked;
  @override
  Future<VoiceChoice> chooseVoice(String id) async =>
      picked = VoiceChoice(id, picked.choices);

  @override
  Future<Uint8List> say(String text, {String? voice}) async {
    voicesSaid.add(voice);
    await sayWaits?.future;
    saidOutLoud.add(text);
    return Uint8List.fromList(utf8.encode(text));
  }

  @override
  Future<Map<String, dynamic>> sendPhoto(Photo photo) async {
    photos.add(photo);
    return {
      'file_id': 'f1',
      'filepath': '/images/u/f1__photo.png',
      'type': 'image/png',
      'width': photo.width,
      'height': photo.height,
    };
  }

  final documents = <Document>[];

  /// Names of files that the server finds no words in.
  final scans = <String>{};

  /// How many letters the server finds in a file.
  int documentLength = 10;

  @override
  Future<SentDocument> sendDocument(Document document) async {
    if (scans.contains(document.name)) throw NoWordsInDocument(document.name);
    documents.add(document);
    return SentDocument({
      'file_id': document.name,
      'type': document.type,
    }, documentLength);
  }

  @override
  Future<int> documentTokens(
    String? conversationId, {
    required int newDocuments,
  }) async => 1000;

  @override
  Future<String> send(
    String text, {
    String? conversationId,
    String? parentMessageId,
    bool spoken = false,
    bool locked = false,
    List<Map<String, dynamic>>? files,
  }) async {
    if (expiredOnSend) throw SignedOut();
    if (locked) return _sendLocked(text);
    sentFiles.add(files);
    if (spoken) spokenSent.add(text);
    sent.add((text, conversationId, parentMessageId));
    final id = conversationId ?? 'new1';
    final list = store.putIfAbsent(id, () => []);
    list.add(_msg('u${list.length}', true, text));
    list.add(
      Message(
        id: 'a${list.length}',
        fromUser: false,
        text: 'Reply to: $text',
        tools: nextTools,
        pictures: const [],
        failed: false,
        apps: nextApps,
        music: nextMusic,
      ),
    );
    return id;
  }

  /// Asks sent from a locked phone, to the entry with no tools.
  final lockedSent = <String>[];

  /// What Kevin answers a locked phone. Null: 'Reply to: ' and the words.
  String? lockedReply;

  /// False: an older server with no entry for a locked phone.
  bool hasLockedChat = true;

  String _sendLocked(String text) {
    if (!hasLockedChat) throw NoLockedChat();
    lockedSent.add(text);
    final id = 'locked${lockedSent.length}';
    store[id] = [
      _msg('u0', true, text),
      _msg('a1', false, lockedReply ?? 'Reply to: $text'),
    ];
    return id;
  }

  /// What the door for a locked phone answers (Api.quickLocked).
  final lockedAnswers = <String, QuickAnswer>{};
  final lockedAsked = <String>[];
  @override
  Future<QuickAnswer?> quickLocked(String text) async {
    lockedAsked.add(text);
    return lockedAnswers[text];
  }

  int busyReads = 0; // how many times the server still says "working"
  int brokenReads = 0; // how many times the connection breaks first
  @override
  Future<bool> replying(String id) async {
    if (brokenReads > 0) {
      brokenReads--;
      throw const SocketException('the phone cut the connection');
    }
    if (busyReads > 0) {
      busyReads--;
      return true;
    }
    return false;
  }

  @override
  Future<List<Proposal>> proposals() async => const [];

  final myErrands = <Errand>[
    Errand(
      'e1',
      'Look every hour and tell you when this page changes.',
      'live',
      'nothing new',
    ),
  ];
  final questions = <Approval>[
    Approval('a1', 'May Kevin read example.com for you?', 'example.com'),
  ];
  final answers = <(String, bool)>[];

  @override
  Future<List<Errand>> errands() async => myErrands;

  @override
  Future<void> undoErrand(String id) async =>
      myErrands.removeWhere((e) => e.id == id);

  @override
  Future<List<Approval>> approvals() async => questions;

  @override
  Future<void> answerApproval(String id, bool allow) async {
    answers.add((id, allow));
    questions.removeWhere((a) => a.id == id);
  }

  Completer<void>? activityGate; // when set, the diary read waits for it
  @override
  Future<List<ActivityItem>> activity() async {
    await activityGate?.future;
    return rows;
  }

  Weather? sky;
  @override
  Future<Weather?> weather() async => sky;

  final rows = [
    ActivityItem(
      DateTime(2026, 11, 14, 9, 5),
      'fired',
      'The page changed',
      n: 1,
    ),
  ];
  final muted = <String>[];

  // One white pixel, as a PNG file.
  static final pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGA'
    'hKmMIQAAAABJRU5ErkJggg==',
  );

  @override
  Future<Uint8List> picture(String path) async => pixel;

  final fetched = <String>[];
  @override
  Future<Uint8List> video(String path) async {
    fetched.add(path);
    return Uint8List.fromList([0, 0, 0, 24]);
  }

  int undoCalls = 0;
  bool failUndo = false;
  Completer<void>? undoGate; // when set, an undo waits for it
  @override
  Future<void> undoActivity(int n) async {
    undoCalls++;
    await undoGate?.future;
    if (failUndo) throw ApiError(500, 'no');
    final i = rows.indexWhere((r) => r.n == n);
    rows[i] = ActivityItem(rows[i].at, 'todo-undone', rows[i].detail, n: n);
  }

  @override
  Future<void> muteNudges(String word) async => muted.add(word);

  @override
  Future<List<String>> mutedWords() async => [...muted]..sort();

  final unmuted = <String>[];
  @override
  Future<void> unmuteNudges(String word) async {
    unmuted.add(word);
    muted.remove(word);
  }

  @override
  Future<String?> accountEmail() async => 'sam@example.com';

  QuietHours quiet = const QuietHours(22, 7, own: false);
  bool quietFails = false;
  bool quietLoadFails = false;
  @override
  Future<QuietHours> quietHours() async {
    if (quietLoadFails) throw ApiError(502, 'busy');
    return quiet;
  }

  @override
  Future<QuietHours> setQuietHours(int from, int to) async {
    if (quietFails) throw ApiError(502, 'busy');
    return quiet = QuietHours(from, to, own: true);
  }

  WeatherPlace place = const WeatherPlace(null);
  bool placeLoadFails = false;
  @override
  Future<WeatherPlace> weatherPlace() async {
    if (placeLoadFails) throw ApiError(503, 'busy');
    return place;
  }

  /// When set, a save waits for it: a save "on its way".
  Completer<void>? placeGate;
  @override
  Future<WeatherPlace> setWeatherPlace(String zip) async {
    await placeGate?.future;
    if (zip == '00000') throw ApiError(404, 'that ZIP code is not known');
    return place = WeatherPlace(zip);
  }

  @override
  Future<WeatherPlace> useHouseWeather() async =>
      place = const WeatherPlace(null);

  @override
  Future<QuietHours> useHouseQuietHours() async =>
      quiet = const QuietHours(22, 7, own: false);

  bool signedOut = false;
  @override
  Future<void> logout() async {
    signedOut = true;
    refreshCookie = null;
  }
}

/// An account that is not an owner: the errand server's owner-only doors refuse it.
class NotOwnerApi extends FakeApi {
  @override
  Future<List<String>> mutedWords() async => throw NotForThisAccount();
  @override
  Future<QuietHours> quietHours() async => throw NotForThisAccount();
  @override
  Future<List<Approval>> approvals() async => throw NotForThisAccount();
  @override
  Future<List<Errand>> errands() async => throw NotForThisAccount();
  @override
  Future<WeatherPlace> weatherPlace() async => throw NotForThisAccount();
}

/// A server where Unmute fails until [fail] is false.
class FailingUnmuteApi extends FakeApi {
  bool fail = true;
  @override
  Future<void> unmuteNudges(String word) async {
    if (fail) throw ApiError(502, 'busy');
    return super.unmuteNudges(word);
  }
}

/// A server whose sign-out answers only when the test says so.
class SlowLogoutApi extends FakeApi {
  final answer = Completer<void>();
  int logouts = 0;
  @override
  Future<void> logout() async {
    logouts++;
    await answer.future;
    return super.logout();
  }
}

/// A phone text scaler that is not a plain factor: it adds 10 to any size.
class _PlusTen extends TextScaler {
  const _PlusTen();
  @override
  double scale(double fontSize) => fontSize + 10;
  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => 1;
}

/// The phone's encrypted storage, as a plain map, for one test.
Map<String, String> fakePhoneStorage(WidgetTester t) {
  const channel = MethodChannel('io.github.kevin_the_llm/secure_box');
  final saved = <String, String>{};
  final messenger = t.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    final args = call.arguments as Map;
    final key = args['key'] as String?;
    if (call.method == 'read') return saved[key];
    if (call.method == 'write') saved[key!] = args['value'] as String;
    if (call.method == 'delete') saved.remove(key);
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return saved;
}

/// Android's side of the "Hey Kevin" setting, for one test.
class FakeWakeWordPhone {
  FakeWakeWordPhone(WidgetTester t) {
    const channel = MethodChannel('io.github.kevin_the_llm.kevin/wake_word');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, _answer);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    // Without an answer here, the microphone switch waits for ever.
    const widgets = MethodChannel('io.github.kevin_the_llm.kevin/widget');
    messenger.setMockMethodCallHandler(widgets, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(widgets, null));
  }

  String mode = 'off';
  bool isSupported = true;
  bool isAssistant = true;
  bool assistantPageOpened = false;

  /// What the listener says about the last second. Null: it does not run.
  Map<String, Object>? report;

  void hears({required double closestMatch, bool hasSound = true}) {
    report = {
      'isListening': true,
      'hasSound': hasSound,
      'closestMatch': closestMatch,
      'sureEnough': 0.95,
    };
  }

  Future<Object?> _answer(MethodCall call) async {
    switch (call.method) {
      case 'mode':
        return mode;
      case 'setMode':
        mode = (call.arguments as Map)['mode'] as String;
        return true;
      case 'isSupported':
        return isSupported;
      case 'isAssistant':
        return isAssistant;
      case 'chooseAssistant':
        assistantPageOpened = true;
        return true;
      case 'report':
        return report;
    }
    return null;
  }
}

/// Opens the settings page, with every card on the screen.
Future<void> openWakeWordSettings(
  WidgetTester t, {
  VoiceDevice? microphone,
}) async {
  // Tall, so the whole page is on the screen.
  t.view.physicalSize = const Size(400, 4000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final realDevice = VoiceScreen.device;
  VoiceScreen.device = () => microphone ?? QuietSpeaker();
  addTearDown(() => VoiceScreen.device = realDevice);
  await t.pumpWidget(app(SettingsScreen(api: FakeApi(), onSignedOut: () {})));
  await t.pumpAndSettle();
}

/// A phone where the person did not allow the microphone.
class NoMicrophone extends QuietSpeaker {
  @override
  Future<bool> allowed() async => false;
}

/// Plays nothing; writes down what it was given.
class QuietSpeaker implements VoiceDevice {
  final played = <String>[];
  @override
  Future<bool> allowed() async => true;
  @override
  Future<Stream<Uint8List>> listen({bool whileKevinTalks = false}) async =>
      const Stream.empty();
  @override
  Future<void> stopListening() async {}
  @override
  Future<void> play(Uint8List wav) async => played.add(utf8.decode(wav));
  @override
  Future<void> stopPlaying() async {}
  @override
  void dispose() {}
}

// With the app's own theme: a theme that cannot be built must fail a test.
Widget app(Widget home) =>
    MaterialApp(theme: KevinApp.theme(Brightness.light), home: home);

void main() {
  // Kevin moves for ever; a test that waits for the screen to be still
  // would wait for ever too. In tests he is a picture.
  setUpAll(() => KevinAvatar.live = false);

  testWidgets('login shows the server error and stays on the screen', (
    t,
  ) async {
    final api = FakeApi()
      ..wrongPassword = true
      ..refreshCookie = null;
    var done = false;
    await t.pumpWidget(
      app(
        LoginScreen(api: api, onDone: () => done = true, onChangeServer: () {}),
      ),
    );
    await t.enterText(find.byType(TextField).first, 'a@b.c');
    await t.enterText(find.byType(TextField).last, 'nope');
    await t.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await t.pumpAndSettle();
    expect(find.text('Wrong email or password.'), findsOneWidget);
    expect(done, isFalse);
  });

  testWidgets('an empty sign-in is told on the phone, not sent', (t) async {
    final api = FakeApi()
      ..wrongPassword = true
      ..refreshCookie = null;
    await t.pumpWidget(
      app(LoginScreen(api: api, onDone: () {}, onChangeServer: () {})),
    );
    await t.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await t.pumpAndSettle();
    expect(find.text('Type your email and password.'), findsOneWidget);
    expect(find.text('Wrong email or password.'), findsNothing);
  });

  testWidgets('words typed in a chat are kept when the chat closes', (t) async {
    ChatScreen.drafts.clear();
    final api = FakeApi();
    Widget chat() => app(
      ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
    );
    await t.pumpWidget(chat());
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'half a question');
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(chat());
    await t.pumpAndSettle();
    expect(find.text('half a question'), findsOneWidget);
    expect(api.sent, isEmpty);
  });

  testWidgets('a sign-out with a chat open keeps no draft', (t) async {
    ChatScreen.drafts.clear();
    final api = FakeApi();
    Widget chat() => app(
      ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
    );
    await t.pumpWidget(chat());
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'secret words');
    ChatScreen.clearDrafts(); // what signing out does, before the chat closes
    await t.pumpWidget(const SizedBox());
    expect(ChatScreen.drafts, isEmpty);
  });

  testWidgets('a sent message does not come back in the next new chat', (
    t,
  ) async {
    ChatScreen.drafts.clear();
    final api = FakeApi();
    Widget newChat() =>
        app(ChatScreen(api: api, conversation: null, onSignedOut: () {}));
    await t.pumpWidget(newChat());
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'first question');
    await t.pumpWidget(const SizedBox()); // left without sending
    await t.pumpWidget(newChat());
    await t.pumpAndSettle();
    expect(find.text('first question'), findsOneWidget);
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(newChat());
    await t.pumpAndSettle();
    expect(find.text('first question'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1)); // timers of the sent chat
  });

  testWidgets('login success moves on', (t) async {
    final api = FakeApi()..refreshCookie = null;
    var done = false;
    await t.pumpWidget(
      app(
        LoginScreen(api: api, onDone: () => done = true, onChangeServer: () {}),
      ),
    );
    await t.enterText(find.byType(TextField).first, 'a@b.c');
    await t.enterText(find.byType(TextField).last, 'right');
    await t.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await t.pumpAndSettle();
    expect(done, isTrue);
  });

  testWidgets('the chat list opens a chat and shows its messages', (t) async {
    await t.pumpWidget(app(ChatsScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.tap(find.text('Dinner ideas'));
    await t.pumpAndSettle();
    expect(find.text('What can I cook?'), findsOneWidget);
    expect(find.text('Soup.'), findsOneWidget);
  });

  testWidgets('Kevin\'s answers are light text in the dark theme', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: KevinApp.theme(Brightness.light),
        darkTheme: KevinApp.theme(Brightness.dark),
        themeMode: ThemeMode.dark,
        home: ChatsScreen(api: FakeApi(), onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Dinner ideas'));
    await t.pumpAndSettle();
    // The answer is selectable, so its words are in a RenderEditable.
    final answer = t.allRenderObjects.whereType<RenderEditable>().singleWhere(
      (shown) => shown.plainText == 'Soup.',
    );
    expect(answer.text!.style!.color, KevinColors.dark.ink);
  });

  testWidgets('an app card shows and a tap opens its store', (t) async {
    final api = FakeApi();
    api.store['c1'] = [
      Message(
        id: 'a1',
        fromUser: false,
        text: 'Here it is.',
        tools: const ['apps'],
        pictures: const [],
        failed: false,
        apps: const [
          AppCard(
            'play',
            'org.wikipedia',
            'Wikipedia',
            by: 'Wikimedia Foundation',
            summary: 'Read articles',
          ),
        ],
      ),
    ];
    final opened = <AppCard>[];
    openStore = (c) async {
      opened.add(c);
      return null;
    };
    await t.pumpWidget(app(ChatsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.tap(find.text('Dinner ideas'));
    await t.pumpAndSettle();
    expect(find.text('Wikipedia'), findsOneWidget);
    expect(find.text('Wikimedia Foundation'), findsOneWidget);
    await t.tap(find.text('Open in Play Store'));
    await t.pumpAndSettle();
    expect(opened.single.id, 'org.wikipedia');
  });

  testWidgets('an expired login sends the person back to sign in', (t) async {
    var out = false;
    await t.pumpWidget(
      app(
        ChatsScreen(
          api: FakeApi()..expired = true,
          onSignedOut: () => out = true,
        ),
      ),
    );
    // Not pumpAndSettle: this screen keeps its spinner until the app swaps it
    // for the sign-in screen, which is the caller's job.
    await t.pump();
    await t.pump();
    expect(out, isTrue);
  });

  testWidgets('a follow-up goes to the same chat, under the last message', (
    t,
  ) async {
    final api = FakeApi();
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'And for dessert?');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(api.sent.single, ('And for dessert?', 'c1', 'm2'));
    expect(find.text('Reply to: And for dessert?'), findsOneWidget);
  });

  testWidgets('an empty reply is read again until its text is saved', (
    t,
  ) async {
    final api = FakeApi()..emptyReads = 2;
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(find.text('Soup.'), findsOneWidget);
    expect(api.reads, 3);
  });

  testWidgets('a first message starts a new chat', (t) async {
    final api = FakeApi();
    await t.pumpWidget(
      app(ChatScreen(api: api, conversation: null, onSignedOut: () {})),
    );
    await t.enterText(find.byType(TextField), 'Hello');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(api.sent.single, ('Hello', null, null));
    expect(find.text('Reply to: Hello'), findsOneWidget);
  });

  testWidgets(
    'a quick ask in a chat is answered without the model, and saved',
    (t) async {
      final api = FakeApi()
        ..quickAnswers['Office lights on'] = const QuickAnswer(
          'Done. I turned on the office lights.',
          'home',
        );
      await t.pumpWidget(
        app(
          ChatScreen(
            api: api,
            conversation: api.chats.first,
            onSignedOut: () {},
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Office lights on');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pumpAndSettle();
      expect(api.sent, isEmpty);
      expect(api.quickSaved.single, (
        'c1',
        'm2',
        'Office lights on',
        'Done. I turned on the office lights.',
      ));
      expect(find.text('Done. I turned on the office lights.'), findsOneWidget);

      // The next ask is not a quick one: the model gets it, under the answer.
      await t.enterText(find.byType(TextField), 'And a poem?');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(api.quickAsked, ['Office lights on', 'And a poem?']);
      expect(api.sent.single, ('And a poem?', 'c1', 'qr1'));
    },
  );

  testWidgets(
    'a quick ask in a new chat shows, and the next ask starts fresh',
    (t) async {
      final api = FakeApi()
        ..quickAnswers['weather'] = const QuickAnswer(
          'It is 54°F and sunny.',
          'weather',
        );
      await t.pumpWidget(
        app(ChatScreen(api: api, conversation: null, onSignedOut: () {})),
      );
      await t.enterText(find.byType(TextField), 'weather');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pumpAndSettle();
      expect(find.text('weather'), findsOneWidget);
      expect(find.text('It is 54°F and sunny.'), findsOneWidget);
      expect(api.quickSaved, isEmpty);
      expect(api.sent, isEmpty);

      // A new chat on the server cannot hang under an answer it never saved.
      await t.enterText(find.byType(TextField), 'Hello');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(api.sent.single, ('Hello', null, null));
      // The quick lines stay on the screen, above the new chat.
      expect(find.text('It is 54°F and sunny.'), findsOneWidget);
      expect(find.text('Reply to: Hello'), findsOneWidget);
    },
  );

  testWidgets('a quick answer that could not be saved is never a parent', (
    t,
  ) async {
    final api = FakeApi()
      ..quickSaveFails = true
      ..quickAnswers['weather'] = const QuickAnswer('It is sunny.', 'weather');
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'weather');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(find.text('It is sunny.'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'And a poem?');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    // Under the last message the server has, not under the unsaved answer.
    expect(api.sent.single, ('And a poem?', 'c1', 'm2'));
  });

  testWidgets('a photo goes with the next message, and can be removed', (
    t,
  ) async {
    // A real 1x1 PNG, so the preview can be drawn.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAA'
      'DUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
    final asked = <Object?>[];
    final phone =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    phone.setMockMethodCallHandler(
      const MethodChannel('io.github.kevin_the_llm.kevin/music'),
      (call) async {
        asked.add(call.arguments);
        return call.method == 'photo'
            ? {'bytes': png, 'width': 1, 'height': 1}
            : null;
      },
    );
    addTearDown(
      () => phone.setMockMethodCallHandler(
        const MethodChannel('io.github.kevin_the_llm.kevin/music'),
        null,
      ),
    );
    final api = FakeApi();
    await t.pumpWidget(
      app(ChatScreen(api: api, conversation: null, onSignedOut: () {})),
    );
    await t.pumpAndSettle();

    // Picked, then removed: nothing is sent with the next message.
    await pickFrom(t, 'Photos');
    expect(asked.last, {'from': 'gallery'});
    await t.tap(find.bySemanticsLabel('Remove the photo'));
    await t.pumpAndSettle();

    // Taken with the camera and sent with no words: Kevin is asked about it.
    await t.tap(find.byTooltip('Take a photo for Kevin'));
    await t.pumpAndSettle();
    expect(asked.last, {'from': 'camera'});
    await t.tap(find.byTooltip('Send'));
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(api.photos.single.bytes, png);
    expect(api.sent.single.$1, 'What do you see in this picture?');
    expect(api.sentFiles.single!.single['filepath'], '/images/u/f1__photo.png');
    // A photo always goes to the model, never to the quick door.
    expect(api.quickAsked, isEmpty);
  });

  testWidgets('several photos from the gallery go with one message', (t) async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAA'
      'DUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
    final phone =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    phone.setMockMethodCallHandler(
      const MethodChannel('io.github.kevin_the_llm.kevin/music'),
      (call) async {
        if (call.method != 'photo') return null;
        return {
          'photos': [
            for (var w = 1; w <= 3; w++)
              {'bytes': png, 'width': w, 'height': 1},
          ],
        };
      },
    );
    addTearDown(
      () => phone.setMockMethodCallHandler(
        const MethodChannel('io.github.kevin_the_llm.kevin/music'),
        null,
      ),
    );
    final api = FakeApi();
    await t.pumpWidget(
      app(ChatScreen(api: api, conversation: null, onSignedOut: () {})),
    );
    await t.pumpAndSettle();

    // Three picked at once; the second is taken off again.
    await pickFrom(t, 'Photos');
    expect(find.bySemanticsLabel('Remove the photo'), findsNWidgets(3));
    await t.tap(find.bySemanticsLabel('Remove the photo').at(1));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Remove the photo'), findsNWidgets(2));

    await t.tap(find.byTooltip('Send'));
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    // Both, in the order picked, with the one message.
    expect([for (final p in api.photos) p.width], [1, 3]);
    expect(api.sent.single.$1, 'What do you see in these pictures?');
    expect(api.sentFiles.single, hasLength(2));
  });

  /// Answers the phone's calls, like "files" and "pdfPages".
  void answerPhone(Map<String, Object?> answers) {
    final phone =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('io.github.kevin_the_llm.kevin/music');
    phone.setMockMethodCallHandler(channel, (call) async {
      return answers[call.method];
    });
    addTearDown(() => phone.setMockMethodCallHandler(channel, null));
  }

  Map<String, Object> phoneFile(String name) => {
    'name': name,
    'type': 'application/octet-stream',
    'bytes': Uint8List.fromList([1, 2]),
  };

  Future<void> showNewChat(WidgetTester t, FakeApi api) async {
    await t.pumpWidget(
      app(ChatScreen(api: api, conversation: null, onSignedOut: () {})),
    );
    await t.pumpAndSettle();
  }

  Future<void> tapSend(WidgetTester t) async {
    await t.tap(find.byTooltip('Send'));
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
  }

  testWidgets('files go with the next message, and can be removed', (t) async {
    answerPhone({
      'files': {
        'files': [
          phoneFile('lease.pdf'),
          phoneFile('wrong.txt'),
          phoneFile('song.mp3'),
        ],
      },
    });
    final api = FakeApi();
    await showNewChat(t, api);

    await pickFrom(t, 'Files');
    expect(find.textContaining('song.mp3'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Remove wrong.txt'));
    await t.pumpAndSettle();
    await tapSend(t);

    expect([for (final d in api.documents) d.name], ['lease.pdf']);
    expect(api.documents.single.type, 'application/pdf');
    expect(api.sent.single.$1, 'What is in this file?');
    expect(api.quickAsked, isEmpty);
  });

  testWidgets('a scan goes as photos of its pages', (t) async {
    answerPhone({
      'files': {
        'files': [phoneFile('scan.pdf')],
      },
      'pdfPages': {
        'pages': 14,
        'photos': [
          for (var page = 0; page < 10; page++)
            {
              'bytes': Uint8List.fromList([page]),
              'width': 5,
              'height': 7,
            },
        ],
      },
    });
    final api = FakeApi()..scans.add('scan.pdf');
    await showNewChat(t, api);
    await pickFrom(t, 'Files');
    await tapSend(t);

    expect(api.photos, hasLength(10));
    expect(api.sentFiles.single, hasLength(10));
    expect(find.textContaining('first 10 of the 14 pages'), findsOneWidget);
  });

  testWidgets('a file Kevin can not read stays for one more try', (t) async {
    answerPhone({
      'files': {
        'files': [phoneFile('scan.pdf')],
      },
      'pdfPages': {'error': 'unreadable'},
    });
    final api = FakeApi()..scans.add('scan.pdf');
    await showNewChat(t, api);
    await pickFrom(t, 'Files');
    await tapSend(t);

    expect(api.sent, isEmpty);
    expect(find.text('Kevin found no words in scan.pdf.'), findsOneWidget);
    expect(find.bySemanticsLabel('Remove scan.pdf'), findsOneWidget);
  });

  testWidgets('a long file says that Kevin may not read it all', (t) async {
    answerPhone({
      'files': {
        'files': [phoneFile('book.pdf')],
      },
    });
    final api = FakeApi()..documentLength = 5000;
    await showNewChat(t, api);
    await pickFrom(t, 'Files');
    await tapSend(t);
    expect(find.textContaining('book.pdf is long'), findsOneWidget);
  });

  testWidgets('a shared link and file wait in a new chat for Send', (t) async {
    final api = FakeApi();
    final shared = SharedContent(
      text: 'https://news.example/story',
      files: filesFrom([phoneFile('menu.pdf')]),
    );
    await t.pumpWidget(
      app(
        ChatScreen(
          api: api,
          conversation: null,
          shared: shared,
          onSignedOut: () {},
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('https://news.example/story'), findsOneWidget);
    expect(find.text('menu.pdf'), findsOneWidget);
    expect(api.sent, isEmpty);

    await t.tap(find.bySemanticsLabel('Remove menu.pdf'));
    await t.pumpAndSettle();
    await tapSend(t);
    expect(
      api.sent.single.$1,
      'What does this page say? https://news.example/story',
    );
  });

  testWidgets('no more than the most photos go with one message', (t) async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAA'
      'DUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
    final phone =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    phone.setMockMethodCallHandler(
      const MethodChannel('io.github.kevin_the_llm.kevin/music'),
      (call) async {
        if (call.method != 'photo') return null;
        return {
          'photos': [
            for (var i = 0; i < 7; i++) {'bytes': png, 'width': 1, 'height': 1},
          ],
        };
      },
    );
    addTearDown(
      () => phone.setMockMethodCallHandler(
        const MethodChannel('io.github.kevin_the_llm.kevin/music'),
        null,
      ),
    );
    final api = FakeApi();
    await t.pumpWidget(
      app(ChatScreen(api: api, conversation: null, onSignedOut: () {})),
    );
    await t.pumpAndSettle();

    await pickFrom(t, 'Photos');
    await pickFrom(t, 'Photos');
    expect(find.textContaining('Up to $maxPhotos photos'), findsOneWidget);
    await t.tap(find.byTooltip('Send'));
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(api.photos, hasLength(maxPhotos));
    expect(api.sentFiles.single, hasLength(maxPhotos));
  });

  testWidgets('an errand can be undone', (t) async {
    final api = FakeApi();
    await t.pumpWidget(
      app(ErrandsScreen(api: api, onSignedOut: () {}, visible: true)),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('this page changes'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(api.myErrands, isEmpty);
    expect(find.textContaining('No errands'), findsOneWidget);
  });

  testWidgets('a person answers an approval, and it leaves the list', (
    t,
  ) async {
    final api = FakeApi()..rows.clear(); // no news, only the question
    await t.pumpWidget(
      app(
        TodayScreen(
          api: api,
          onSignedOut: () {},
          onAsk: () {},
          onOpenErrands: () {},
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('example.com'), findsOneWidget);
    expect(find.textContaining('I have 1 thing for you.'), findsOneWidget);
    await t.tap(find.text('No'));
    await t.pumpAndSettle();
    expect(api.answers.single, ('a1', false));
    expect(find.textContaining('example.com'), findsNothing);
    expect(find.textContaining('Nothing waits for you.'), findsOneWidget);
  });

  testWidgets('activity shows plain words, not codes', (t) async {
    await t.pumpWidget(
      app(ActivityScreen(api: FakeApi(), onSignedOut: () {}, visible: true)),
    );
    await t.pumpAndSettle();
    expect(find.text('Found'), findsOneWidget);
    expect(find.textContaining('The page changed'), findsOneWidget);
    expect(find.textContaining('2026-11-14 9:05 AM'), findsOneWidget);
  });

  testWidgets('a to-do Kevin added can be undone', (t) async {
    final api = FakeApi()
      ..rows.add(
        ActivityItem(
          DateTime(2026, 11, 14, 10),
          'todo-added',
          'Buy milk',
          n: 2,
        ),
      );
    await t.pumpWidget(
      app(ActivityScreen(api: api, onSignedOut: () {}, visible: true)),
    );
    await t.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget); // not on the "Found" row
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(find.text('Taken off the to-do list'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('a failed undo keeps the list, and a double tap sends one', (
    t,
  ) async {
    final api = FakeApi()
      ..rows.add(
        ActivityItem(
          DateTime(2026, 11, 14, 10),
          'todo-added',
          'Buy milk',
          n: 2,
        ),
      )
      ..failUndo = true
      ..undoGate = Completer<void>();
    await t.pumpWidget(
      app(
        Scaffold(
          body: ActivityScreen(api: api, onSignedOut: () {}, visible: true),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Undo'));
    await t.tap(find.text('Undo'));
    api.undoGate!.complete();
    await t.pumpAndSettle();
    expect(api.undoCalls, 1);
    expect(find.text('That did not work. Try again.'), findsOneWidget);
    expect(find.text('Buy milk'), findsOneWidget, reason: 'the list stays');
  });

  testWidgets('a tap while the list reloads after an undo sends nothing', (
    t,
  ) async {
    final api = FakeApi()
      ..rows.add(
        ActivityItem(
          DateTime(2026, 11, 14, 10),
          'todo-added',
          'Buy milk',
          n: 2,
        ),
      );
    await t.pumpWidget(
      app(
        Scaffold(
          body: ActivityScreen(api: api, onSignedOut: () {}, visible: true),
        ),
      ),
    );
    await t.pumpAndSettle();
    api.activityGate = Completer<void>();
    await t.tap(find.text('Undo'));
    await t.pump();
    await t.tap(find.text('Undo')); // the old list is still on the screen
    api.activityGate!.complete();
    await t.pumpAndSettle();
    expect(api.undoCalls, 1);
  });

  testWidgets('a mute word that is too short is told', (t) async {
    final api = FakeApi()
      ..rows.add(
        ActivityItem(
          DateTime(2026, 11, 14, 8),
          'nudge',
          'Rain at 3. The picnic is at 4.',
          n: 3,
        ),
      );
    await t.pumpWidget(
      app(
        Scaffold(
          body: ActivityScreen(api: api, onSignedOut: () {}, visible: true),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Mute'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'ab');
    await t.tap(find.text('Stop them'));
    await t.pumpAndSettle();
    expect(api.muted, isEmpty);
    expect(find.text('Type a word of 3 letters or more.'), findsOneWidget);
  });

  testWidgets('a nudge can be muted by a word', (t) async {
    final api = FakeApi()
      ..rows.add(
        ActivityItem(
          DateTime(2026, 11, 14, 8),
          'nudge',
          'Rain at 3. The picnic is at 4.',
          n: 3,
        ),
      );
    await t.pumpWidget(
      app(ActivityScreen(api: api, onSignedOut: () {}, visible: true)),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Mute'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), ' picnic ');
    await t.tap(find.text('Stop them'));
    await t.pumpAndSettle();
    expect(api.muted, ['picnic']);
  });

  testWidgets('the home screen shows the question and how many are new', (
    t,
  ) async {
    useSecureBox();
    await t.pumpWidget(app(HomeScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(find.text('1'), findsOneWidget); // the number on the Errands button
    expect(find.textContaining('example.com'), findsOneWidget);
    await t.tap(find.byTooltip('Errands'));
    await t.pumpAndSettle();
    expect(find.text('Kevin watches'), findsOneWidget);
    expect(find.text('Now · 1'), findsOneWidget);
    expect(find.textContaining('this page changes'), findsOneWidget);
  });

  testWidgets('"type" on a home screen widget opens a new chat', (t) async {
    const channel = MethodChannel('io.github.kevin_the_llm.kevin/widget');
    final messenger = t.binding.defaultBinaryMessenger;
    var waiting = true; // the tap that opened the app
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'takeType') return null;
      final w = waiting;
      waiting = false;
      return w;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await t.pumpWidget(app(HomeScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(find.byType(ChatScreen), findsOneWidget);
    expect(find.text('Message Kevin'), findsOneWidget);

    // A second tap while that chat is open: the old chat goes, one new chat
    // comes, and one Back is home.
    final first = t.state(find.byType(ChatScreen));
    waiting = true;
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('type')),
      (_) {},
    );
    await t.pumpAndSettle();
    expect(find.byType(ChatScreen), findsOneWidget);
    expect(t.state(find.byType(ChatScreen)), isNot(same(first)));
    Navigator.of(t.element(find.byType(ChatScreen))).pop();
    await t.pumpAndSettle();
    expect(find.byType(ChatScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('the home screen shows the weather when the server has it', (
    t,
  ) async {
    final api = FakeApi()
      ..sky = const Weather(WeatherSky.rain, temp: 41, text: 'Light Rain');
    await t.pumpWidget(
      MaterialApp(
        home: HomeScreen(api: api, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('41°F · Light Rain'), findsOneWidget);
    expect(
      t.widget<KevinAvatar>(find.byType(KevinAvatar).first).hold,
      KevinHold.umbrella,
    );
  });

  testWidgets('with no weather the home screen is as before', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: HomeScreen(api: FakeApi(), onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('°'), findsNothing);
    expect(
      t.widget<KevinAvatar>(find.byType(KevinAvatar).first).hold,
      KevinHold.none,
    );
  });

  // A Pixel Tablet: 1280 x 800 for the app, in both directions.
  for (final size in const [Size(1280, 800), Size(800, 1280)]) {
    testWidgets('on a tablet (${size.width.round()} wide) nothing is cut off '
        'and the cards stay in the middle', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final api = FakeApi();
      await t.pumpWidget(
        MaterialApp(
          home: HomeScreen(api: api, onSignedOut: () {}),
        ),
      );
      await t.pumpAndSettle();
      // A cut-off part would be an error, and the test would stop here.
      expect(t.takeException(), isNull);
      final card = t.getRect(find.byType(SoftCard).first);
      expect(card.width, lessThanOrEqualTo(Narrow.wide));
      expect(card.center.dx, closeTo(size.width / 2, 1));
      final bar = t.getRect(find.byType(AskBar));
      expect(bar.width, lessThanOrEqualTo(Narrow.wide));
      expect(bar.center.dx, closeTo(size.width / 2, 1));
      // Kevin is in the middle of the wide hill.
      expect(
        t.getCenter(find.byType(KevinAvatar).first).dx,
        closeTo(size.width / 2, 1),
      );

      await t.tap(find.byTooltip('Chats'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(find.text(api.chats.first.title));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(
        t.getRect(find.byType(TextField)).width,
        lessThanOrEqualTo(Narrow.wide),
      );
    });
  }

  testWidgets('on a tablet the newest messages stay in view when the keyboard '
      'opens', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = FakeApi();
    api.store['c1'] = [
      for (var i = 0; i < 30; i++)
        FakeApi._msg('m$i', i.isEven, 'Message number $i'),
    ];
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    bool seen(String text) {
      final r = t.getRect(find.text(text));
      final list = t.getRect(find.byType(ListView));
      return r.top >= list.top - 1 && r.bottom <= list.bottom + 1;
    }

    expect(seen('Message number 29'), isTrue);
    // The keyboard takes the lower half of the screen.
    t.view.viewInsets = const FakeViewPadding(bottom: 420);
    addTearDown(t.view.resetViewInsets);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Message number 29'), findsOneWidget);
    expect(seen('Message number 29'), isTrue);
    expect(
      t.getRect(find.byType(TextField)).bottom,
      lessThanOrEqualTo(800 - 420),
    );
  });

  testWidgets('with the speaker on, a typed message gets a spoken answer', (
    t,
  ) async {
    final speaker = QuietSpeaker();
    VoiceScreen.device = () => speaker;
    addTearDown(() => VoiceScreen.device = PhoneVoice.new);
    final saved = fakePhoneStorage(t);
    final api = FakeApi();
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    // Off at first: a typed message gets a typed answer only.
    await t.enterText(find.byType(TextField), 'One');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(api.saidOutLoud, isEmpty);
    expect(api.spokenSent, isEmpty);

    // The switch is on the settings page; a chat reads it when it opens.
    saved['aloud'] = '1';
    await t.pumpWidget(
      app(
        ChatScreen(
          key: UniqueKey(),
          api: api,
          conversation: api.chats.first,
          onSignedOut: () {},
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'How are you today?');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    // The answer is made to be spoken, and it is read out loud.
    expect(api.spokenSent, ['How are you today?']);
    expect(api.saidOutLoud.join(' '), contains('Reply to: How are you today?'));
    expect(speaker.played.join(' '), contains('Reply to: How are you today?'));

    // "Only speak when I talk" overrules it.
    saved['quiet-when-typed'] = '1';
    api.saidOutLoud.clear();
    await t.pumpWidget(
      app(
        ChatScreen(
          key: UniqueKey(),
          api: api,
          conversation: api.chats.first,
          onSignedOut: () {},
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'And tomorrow?');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(api.sent.last.$1, 'And tomorrow?');
    expect(api.saidOutLoud, isEmpty);
  });

  testWidgets('with the speaker on, a timer is set before the answer is read', (
    t,
  ) async {
    final speaker = QuietSpeaker();
    VoiceScreen.device = () => speaker;
    addTearDown(() => VoiceScreen.device = PhoneVoice.new);
    fakePhoneStorage(t)['aloud'] = '1';
    final playedWhenSet = <int>[];
    final realRunMusic = runMusic;
    runMusic = (step) async {
      playedWhenSet.add(speaker.played.length);
      return null;
    };
    addTearDown(() => runMusic = realRunMusic);
    final api = FakeApi()
      ..quickAnswers['Set a timer for 5 minutes'] = const QuickAnswer(
        'A timer of 5 minutes.',
        'clock',
        form: '{"device": "clock", "do": "timer", "seconds": 300}',
      );
    await t.pumpWidget(
      app(ChatScreen(api: api, conversation: null, onSignedOut: () {})),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Set a timer for 5 minutes');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(playedWhenSet, [0]);
    expect(speaker.played, ['A timer of 5 minutes.']);
  });

  testWidgets('a chat that only switched things goes to the Home list', (
    t,
  ) async {
    final api = FakeApi()..nextTools = const ['home'];
    await t.pumpWidget(
      app(ChatScreen(api: api, conversation: null, onSignedOut: () {})),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Turn on the lights');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(api.archived, [('new1', true)]);
  });

  testWidgets('a normal chat stays in the normal list', (t) async {
    final api = FakeApi()..nextTools = const ['home', 'web'];
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Lights on and the news');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(api.archived, isEmpty);
  });

  testWidgets('the Home tab shows the home chats', (t) async {
    final api = FakeApi()
      ..homeChats.add(Conversation('h1', 'Lights on', null, archived: true));
    await t.pumpWidget(app(ChatsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(find.text('Dinner ideas'), findsOneWidget);
    expect(find.text('Lights on'), findsNothing);
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    expect(find.text('Lights on'), findsOneWidget);
    expect(find.text('Dinner ideas'), findsNothing);
  });

  test('which chats are home chats', () {
    Message m(bool user, [List<String> tools = const []]) => Message(
      id: 'x',
      fromUser: user,
      text: 't',
      tools: tools,
      pictures: const [],
      failed: false,
    );
    expect(
      isHomeChat([
        m(true),
        m(false, ['home']),
      ]),
      isTrue,
    );
    expect(
      isHomeChat([
        m(true),
        m(false, ['music']),
      ]),
      isTrue,
    );
    expect(
      isHomeChat([
        m(true),
        m(false, ['home']),
        m(true),
        m(false, ['home', 'music']),
      ]),
      isTrue,
    );
    // An answer with no tool is a talk, not a switch.
    expect(
      isHomeChat([
        m(true),
        m(false, ['home']),
        m(true),
        m(false),
      ]),
      isFalse,
    );
    expect(
      isHomeChat([
        m(true),
        m(false, ['home', 'web']),
      ]),
      isFalse,
    );
    expect(isHomeChat([m(true)]), isFalse);
    // A long chat is a talk, even about the house.
    expect(
      isHomeChat([
        for (var i = 0; i < 5; i++) ...[
          m(true),
          m(false, ['home']),
        ],
      ]),
      isFalse,
    );
  });

  testWidgets('the settings page opens the diary', (t) async {
    fakePhoneStorage(t);
    await t.pumpWidget(app(HomeScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(find.byTooltip('Diary'), findsNothing);
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await t.tap(find.text('Diary'));
    await t.pumpAndSettle();
    expect(find.text('Found'), findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Ask Kevin anything'), findsOneWidget);
  });

  testWidgets('the Settings button opens the settings page', (t) async {
    fakePhoneStorage(t);
    await t.pumpWidget(app(HomeScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('Signed in as sam@example.com'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Server: https://chat.example'), findsOneWidget);
  });

  testWidgets('the settings page saves read out loud and nudges', (t) async {
    final saved = fakePhoneStorage(t);
    await t.pumpWidget(app(SettingsScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.tap(find.text('Read answers out loud'));
    await t.pumpAndSettle();
    expect(saved['aloud'], '1');
    await t.ensureVisible(find.text('Nudges and reminders'));
    await t.pumpAndSettle();
    await t.tap(find.text('Nudges and reminders'));
    await t.pumpAndSettle();
    expect(saved['nudges-off'], '1');
  });

  testWidgets('"Only speak when I talk" is saved, and turns off reading out '
      'loud while it is on', (t) async {
    final saved = fakePhoneStorage(t)..['aloud'] = '1';
    await t.pumpWidget(app(SettingsScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    SwitchListTile readAloud() =>
        t.widget(find.widgetWithText(SwitchListTile, 'Read answers out loud'));
    expect(readAloud().value, isTrue);

    await t.tap(find.text('Only speak when I talk'));
    await t.pumpAndSettle();
    expect(saved['quiet-when-typed'], '1');
    expect(readAloud().value, isFalse);
    expect(readAloud().onChanged, isNull);

    // Off again: the earlier choice comes back.
    await t.tap(find.text('Only speak when I talk'));
    await t.pumpAndSettle();
    expect(saved['quiet-when-typed'], '0');
    expect(readAloud().value, isTrue);
  });

  testWidgets('the settings page changes the look and the text size', (
    t,
  ) async {
    final saved = fakePhoneStorage(t);
    addTearDown(() => looks.value = Looks.standard);
    await t.pumpWidget(app(SettingsScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.tap(find.text('Dark'));
    await t.tap(find.text('Large'));
    await t.pumpAndSettle();
    expect(looks.value.theme, ThemeMode.dark);
    expect(looks.value.textScale, 1.2);
    expect(saved['look'], 'dark');
    expect(saved['text-size'], 'large');
    // The next start reads the same choices back.
    looks.value = Looks.standard;
    await loadLooks();
    expect(looks.value.theme, ThemeMode.dark);
    expect(looks.value.textScale, 1.2);
  });

  testWidgets('a muted word can be allowed again', (t) async {
    fakePhoneStorage(t);
    final api = FakeApi()..muted.addAll(['picnic', 'rain']);
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(find.text('rain'), findsOneWidget);
    await t.ensureVisible(find.text('picnic'));
    await t.pumpAndSettle();
    await t.tap(find.text('picnic'));
    await t.pumpAndSettle();
    expect(api.unmuted, ['picnic']);
    expect(find.text('picnic'), findsNothing);
    expect(find.text('rain'), findsOneWidget);
  });

  testWidgets('a failed unmute says so, and the next one clears it', (t) async {
    fakePhoneStorage(t);
    final api = FailingUnmuteApi()..muted.addAll(['picnic', 'rain']);
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('picnic'));
    await t.pumpAndSettle();
    await t.tap(find.text('picnic'));
    await t.pumpAndSettle();
    expect(find.textContaining('could not unmute'), findsOneWidget);
    api.fail = false;
    await t.ensureVisible(find.text('picnic'));
    await t.pumpAndSettle();
    await t.tap(find.text('picnic'));
    await t.pumpAndSettle();
    expect(find.textContaining('could not unmute'), findsNothing);
    expect(find.text('picnic'), findsNothing);
  });

  testWidgets("the chosen text size keeps the phone's own way to scale", (
    t,
  ) async {
    addTearDown(() => looks.value = Looks.standard);
    late TextScaler seen;
    Widget probe() => Builder(
      builder: (c) {
        seen = MediaQuery.textScalerOf(c);
        return const SizedBox();
      },
    );
    // A phone that grows big letters less, like Android 14: +10 for any size.
    await t.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: _PlusTen()),
        child: Builder(builder: (c) => withTextSize(c, probe())),
      ),
    );
    expect(seen.scale(10), 20); // Normal: the phone's scaler, untouched
    looks.value = const Looks(ThemeMode.system, 1.2);
    await t.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: _PlusTen()),
        child: Builder(builder: (c) => withTextSize(c, probe())),
      ),
    );
    expect(seen.scale(10), 24);
    expect(seen.scale(30), closeTo(48, 0.001));
  });

  testWidgets('Sign out still signs out when the page closes first', (t) async {
    fakePhoneStorage(t);
    var out = false;
    final api = SlowLogoutApi();
    await t.pumpWidget(
      app(
        Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.of(c).push(
              MaterialPageRoute(
                builder: (_) =>
                    SettingsScreen(api: api, onSignedOut: () => out = true),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Sign out'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(find.text('Sign out'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sign out'));
    await t.pump();
    // Back while the server has not answered the sign-out yet.
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    api.answer.complete();
    await t.pumpAndSettle();
    expect(out, isTrue);
  });

  testWidgets('nudges are not wanted after a sign-out or when switched off', (
    t,
  ) async {
    final saved = fakePhoneStorage(t);
    final api = FakeApi();
    expect(await nudgesStillWanted(api), isTrue);
    saved['nudges-off'] = '1';
    expect(await nudgesStillWanted(api), isFalse);
    saved['nudges-off'] = '0';
    await api.logout();
    expect(await nudgesStillWanted(api), isFalse);
  });

  testWidgets('a second tap on Sign out does nothing', (t) async {
    fakePhoneStorage(t);
    var outs = 0;
    final api = SlowLogoutApi();
    await t.pumpWidget(
      app(SettingsScreen(api: api, onSignedOut: () => outs++)),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Sign out'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(find.text('Sign out'));
    await t.pumpAndSettle();
    await t.tap(find.byType(OutlinedButton));
    await t.pump();
    await t.tap(find.byType(OutlinedButton), warnIfMissed: false);
    await t.pump();
    api.answer.complete();
    await t.pumpAndSettle();
    expect(api.logouts, 1);
    expect(outs, 1);
  });

  testWidgets('a muted word shows without marks that turn text around', (
    t,
  ) async {
    fakePhoneStorage(t);
    final api = FakeApi()..muted.addAll(['\u202Erain', '\u202E\u2066']);
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(find.text('rain'), findsOneWidget);
    expect(
      find.byType(SoftChip),
      findsOneWidget,
    ); // a marks-only word is left out
    await t.ensureVisible(find.text('rain'));
    await t.pumpAndSettle();
    await t.tap(find.text('rain'));
    await t.pumpAndSettle();
    expect(api.unmuted, ['\u202Erain']);
  });

  testWidgets('Sign out from Settings closes it and reaches the sign-in step', (
    t,
  ) async {
    fakePhoneStorage(t);
    var outs = 0;
    final api = FakeApi();
    await t.pumpWidget(app(HomeScreen(api: api, onSignedOut: () => outs++)));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Sign out'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(find.text('Sign out'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    expect(api.signedOut, isTrue);
    expect(outs, 1);
    expect(find.byType(SettingsScreen), findsNothing);
  });

  testWidgets("quiet hours show, change, and go back to the house's hours", (
    t,
  ) async {
    fakePhoneStorage(t);
    final api = FakeApi();
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text("These are the house's hours."),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('from 10:00 PM to 7:00 AM'), findsOneWidget);
    await t.ensureVisible(find.byType(DropdownButton<int>).first);
    await t.pumpAndSettle();
    await t.tap(find.text('10:00 PM'));
    await t.pumpAndSettle();
    await t.tap(find.text('8:00 PM').last);
    await t.pumpAndSettle();
    expect(api.quiet.from, 20);
    expect(api.quiet.own, isTrue);
    expect(find.textContaining('from 8:00 PM to 7:00 AM'), findsOneWidget);
    expect(find.text("These are the house's hours."), findsNothing);
    await t.ensureVisible(find.text("Use the house's hours"));
    await t.pumpAndSettle();
    await t.tap(find.text("Use the house's hours"));
    await t.pumpAndSettle();
    expect(api.quiet.own, isFalse);
    expect(find.textContaining('from 10:00 PM to 7:00 AM'), findsOneWidget);
  });

  testWidgets('the hour pickers stay in place when the hours become your own', (
    t,
  ) async {
    fakePhoneStorage(t);
    final api = FakeApi();
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text("These are the house's hours."),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(find.byType(DropdownButton<int>).last);
    await t.pumpAndSettle();
    final before = t.getTopLeft(find.byType(DropdownButton<int>).last);
    await t.tap(find.text('10:00 PM'));
    await t.pumpAndSettle();
    await t.tap(find.text('8:00 PM').last);
    await t.pumpAndSettle();
    expect(find.text("Use the house's hours"), findsOneWidget);
    expect(t.getTopLeft(find.byType(DropdownButton<int>).last), before);
  });

  testWidgets('quiet hours that failed to load come with Try again', (t) async {
    fakePhoneStorage(t);
    final api = FakeApi()..quietLoadFails = true;
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.textContaining('cannot get your quiet hours'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    api.quietLoadFails = false;
    await t.ensureVisible(find.text('Try again'));
    await t.pumpAndSettle();
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.textContaining('cannot get your quiet hours'), findsNothing);
    expect(find.textContaining('from 10:00 PM to 7:00 AM'), findsOneWidget);
  });

  testWidgets('a failed save shows no Try again, which would only reload', (
    t,
  ) async {
    fakePhoneStorage(t);
    final api = FakeApi()..quietFails = true;
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text("These are the house's hours."),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(find.byType(DropdownButton<int>).last);
    await t.pumpAndSettle();
    await t.tap(find.text('7:00 AM'));
    await t.pumpAndSettle();
    await t.tap(find.text('9:00 AM').last);
    await t.pumpAndSettle();
    expect(find.textContaining('could not save'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('a quiet hours change that fails says so and keeps the old', (
    t,
  ) async {
    fakePhoneStorage(t);
    final api = FakeApi()..quietFails = true;
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text("These are the house's hours."),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(find.byType(DropdownButton<int>).last);
    await t.pumpAndSettle();
    await t.tap(find.text('7:00 AM'));
    await t.pumpAndSettle();
    await t.tap(find.text('9:00 AM').last);
    await t.pumpAndSettle();
    expect(
      find.textContaining('could not save your quiet hours'),
      findsOneWidget,
    );
    expect(find.textContaining('from 10:00 PM to 7:00 AM'), findsOneWidget);
  });

  testWidgets(
    'an account that is not an owner keeps Settings open and sees no owner parts',
    (t) async {
      fakePhoneStorage(t);
      var out = 0;
      await t.pumpWidget(
        app(SettingsScreen(api: NotOwnerApi(), onSignedOut: () => out++)),
      );
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.textContaining("for the owners' accounts"),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Muted words'), findsNothing);
      expect(find.text('Quiet hours'), findsNothing);
      expect(find.text('Weather place'), findsNothing);
      expect(out, 0);
    },
  );

  testWidgets(
    'an account that is not an owner is not signed out on the home screen',
    (t) async {
      var out = 0;
      await t.pumpWidget(
        app(HomeScreen(api: NotOwnerApi(), onSignedOut: () => out++)),
      );
      await t.pumpAndSettle();
      expect(out, 0);
      expect(find.text('Ask Kevin anything'), findsOneWidget);
    },
  );

  testWidgets('an account that is not an owner opening the errands hears why', (
    t,
  ) async {
    await t.pumpWidget(
      app(WatchScreen(api: NotOwnerApi(), onSignedOut: () {}, onAsk: () {})),
    );
    await t.pumpAndSettle();
    expect(find.textContaining("for the owners' accounts"), findsOneWidget);
    expect(find.textContaining('cannot reach the errand server'), findsNothing);
  });

  testWidgets("Kevin's voice is picked, and each voice can be heard first", (
    t,
  ) async {
    fakePhoneStorage(t);
    final speaker = QuietSpeaker();
    VoiceScreen.device = () => speaker;
    addTearDown(() => VoiceScreen.device = PhoneVoice.new);
    final api = FakeApi();
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Male, calm'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(find.byTooltip('Listen to Male, calm'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Listen to Male, calm'));
    await t.pumpAndSettle();
    expect(api.voicesSaid.last, 'en_US-ryan-medium');
    expect(speaker.played, isNotEmpty);
    expect(
      api.picked.voice,
      'en_US-hfc_female-medium',
    ); // listening picks nothing
    await t.tap(find.text('Male, calm'));
    await t.pumpAndSettle();
    expect(api.picked.voice, 'en_US-ryan-medium');
  });

  testWidgets('a weather place is set by ZIP code and goes back to the house', (
    t,
  ) async {
    fakePhoneStorage(t);
    final api = FakeApi();
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.textContaining('are for the house'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.enterText(find.widgetWithText(TextField, 'ZIP code'), '80202');
    await t.ensureVisible(find.text('Save'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(api.place.zip, '80202');
    expect(find.textContaining('for ZIP 80202'), findsOneWidget);
    await t.ensureVisible(find.text("Use the house's weather"));
    await t.pumpAndSettle();
    await t.tap(find.text("Use the house's weather"));
    await t.pumpAndSettle();
    expect(api.place.own, isFalse);
    expect(find.textContaining('are for the house'), findsOneWidget);
  });

  testWidgets('the weather place words are read out, not hidden in the box', (
    t,
  ) async {
    final semantics = t.ensureSemantics();
    fakePhoneStorage(t);
    await t.pumpWidget(app(SettingsScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.textContaining('are for the house'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.bySemanticsLabel(RegExp('are for the house')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Weather place')), findsOneWidget);
    // On the phone the whole card had become the text box's node.
    final words = t.getSemantics(find.text('Weather place'));
    expect(words.getSemanticsData().flagsCollection.isTextField, isFalse);
    semantics.dispose();
  });

  testWidgets('a save error shows right under the ZIP box', (t) async {
    final semantics = t.ensureSemantics();
    fakePhoneStorage(t);
    final api = FakeApi()..place = const WeatherPlace('80202');
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.textContaining('for ZIP 80202'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.enterText(find.widgetWithText(TextField, 'ZIP code'), '00000');
    await t.ensureVisible(find.text('Save'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    final line = t.getSemantics(
      find.text('Kevin does not know that ZIP code.'),
    );
    expect(line.label, 'Kevin does not know that ZIP code.'); // only the error
    expect(line.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
    final error = t.getTopLeft(find.text('Kevin does not know that ZIP code.'));
    final button = t.getTopLeft(find.text("Use the house's weather"));
    expect(error.dy, lessThan(button.dy));
    semantics.dispose();
  });

  testWidgets('an old error goes away while a new save is on its way', (
    t,
  ) async {
    fakePhoneStorage(t);
    final api = FakeApi();
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.textContaining('are for the house'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.enterText(find.widgetWithText(TextField, 'ZIP code'), '00000');
    await t.ensureVisible(find.text('Save'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('Kevin does not know that ZIP code.'), findsOneWidget);
    api.placeGate = Completer<void>();
    await t.enterText(find.widgetWithText(TextField, 'ZIP code'), '80202');
    await t.tap(find.text('Save'));
    await t.pump();
    expect(find.text('Kevin does not know that ZIP code.'), findsNothing);
    api.placeGate!.complete();
    await t.pumpAndSettle();
    expect(find.textContaining('for ZIP 80202'), findsOneWidget);
  });

  testWidgets('no ZIP box until the weather place is known', (t) async {
    fakePhoneStorage(t);
    final api = FakeApi()..placeLoadFails = true;
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.textContaining('cannot get your weather place'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.widgetWithText(TextField, 'ZIP code'), findsNothing);
    api.placeLoadFails = false;
    await t.ensureVisible(find.text('Try again'));
    await t.pumpAndSettle();
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'ZIP code'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('a wrong or unknown ZIP code says why and changes nothing', (
    t,
  ) async {
    fakePhoneStorage(t);
    final api = FakeApi();
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.textContaining('are for the house'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.enterText(find.widgetWithText(TextField, 'ZIP code'), '802');
    await t.ensureVisible(find.text('Save'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('Type the 5 digits of a US ZIP code.'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'ZIP code'), '00000');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('Kevin does not know that ZIP code.'), findsOneWidget);
    expect(api.place.own, isFalse);
  });

  testWidgets('the same from and to hour says there are no quiet hours', (
    t,
  ) async {
    fakePhoneStorage(t);
    final api = FakeApi()..quiet = const QuietHours(21, 21, own: true);
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.textContaining('No quiet hours'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('from 9:00 PM to 9:00 PM'), findsNothing);
  });

  testWidgets('the quiet hour pickers fit a narrow phone at a big text size', (
    t,
  ) async {
    fakePhoneStorage(t);
    t.view.physicalSize = const Size(320, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: KevinApp.theme(Brightness.light),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 1400),
            textScaler: TextScaler.linear(1.56),
          ),
          child: SettingsScreen(api: FakeApi(), onSignedOut: () {}),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Quiet hours'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('Sign out on the settings page signs out', (t) async {
    fakePhoneStorage(t);
    var out = false;
    final api = FakeApi();
    await t.pumpWidget(
      app(SettingsScreen(api: api, onSignedOut: () => out = true)),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Sign out'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(find.text('Sign out'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    expect(api.signedOut, isTrue);
    expect(out, isTrue);
  });

  testWidgets('the settings page shows the app version', (t) async {
    fakePhoneStorage(t);
    appVersion = () async => '9.8.7';
    addTearDown(() => appVersion = () async => null);
    await t.pumpWidget(app(SettingsScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Kevin app version 9.8.7'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Kevin app version 9.8.7'), findsOneWidget);
  });

  testWidgets('a choice bar keeps each word on one line at a big text size', (
    t,
  ) async {
    await t.pumpWidget(
      app(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.1)),
          child: Center(
            child: SizedBox(
              width: 320,
              child: Segments(
                const ['Small', 'Normal', 'Large'],
                index: 0,
                onPick: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    final small = t.getSize(find.text('Small')).height;
    expect(t.getSize(find.text('Normal')).height, small);
    expect(t.getSize(find.text('Large')).height, small);
  });

  testWidgets('a header button with a number is read out with its name', (
    t,
  ) async {
    final semantics = t.ensureSemantics();
    await t.pumpWidget(
      app(
        Scaffold(
          body: SquareButton(
            Icons.checklist,
            tooltip: 'Errands',
            count: 1,
            onTap: () {},
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Errands, 1 new'), findsOneWidget);
    expect(find.bySemanticsLabel('1'), findsNothing);
    semantics.dispose();
  });

  testWidgets('with the microphone off the home screen has no talk button', (
    t,
  ) async {
    phoneParts.value = const PhoneParts(mic: false, camera: true);
    addTearDown(() => phoneParts.value = PhoneParts.all);
    await t.pumpWidget(app(HomeScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(find.byTooltip('Talk with Kevin'), findsNothing);
    expect(find.text('Ask Kevin anything'), findsOneWidget);
  });

  testWidgets('a chat hides the microphone and the camera when they are off', (
    t,
  ) async {
    final api = FakeApi();
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byTooltip('Talk with Kevin'), findsOneWidget);
    expect(find.byTooltip('Take a photo for Kevin'), findsOneWidget);
    phoneParts.value = const PhoneParts(mic: false, camera: false);
    addTearDown(() => phoneParts.value = PhoneParts.all);
    await t.pumpWidget(
      app(
        ChatScreen(
          key: UniqueKey(),
          api: api,
          conversation: api.chats.first,
          onSignedOut: () {},
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byTooltip('Talk with Kevin'), findsNothing);
    expect(find.byTooltip('Take a photo for Kevin'), findsNothing);
    expect(
      find.byTooltip('Send Kevin photos or files'),
      findsOneWidget,
    ); // gallery stays
    expect(find.byTooltip('Send'), findsOneWidget);
    // An empty box: the button puts the cursor in the box, it sends nothing.
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump();
    expect(
      t.widget<TextField>(find.byType(TextField)).focusNode?.hasFocus,
      isTrue,
    );
    // Back hid the keyboard but the box kept its focus: a tap shows it again.
    t.testTextInput.log.clear();
    await t.tap(find.byTooltip('Send'));
    await t.pump();
    expect(
      t.testTextInput.log.map((call) => call.method),
      contains('TextInput.show'),
    );
    expect(api.sent, isEmpty);
    await t.enterText(find.byType(TextField), 'Typed only');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(api.sent.map((s) => s.$1), contains('Typed only'));
  });

  testWidgets('a storage that cannot be read keeps the microphone and camera '
      'off', (t) async {
    const channel = MethodChannel('io.github.kevin_the_llm/secure_box');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => throw PlatformException(code: 'broken'),
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    addTearDown(() => phoneParts.value = PhoneParts.all);
    await loadPhoneParts();
    expect(phoneParts.value.mic, isFalse);
    expect(phoneParts.value.camera, isFalse);
    expect(await Store.setMicOff(true), isFalse);
  });

  testWidgets('the settings page saves the microphone and camera choices', (
    t,
  ) async {
    final saved = fakePhoneStorage(t);
    addTearDown(() => phoneParts.value = PhoneParts.all);
    await t.pumpWidget(app(SettingsScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Microphone'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(find.text('Microphone'));
    await t.pumpAndSettle();
    await t.tap(find.text('Microphone'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Camera'));
    await t.pumpAndSettle();
    await t.tap(find.text('Camera'));
    await t.pumpAndSettle();
    expect(saved['mic-off'], '1');
    expect(saved['camera-off'], '1');
    expect(phoneParts.value.mic, isFalse);
    expect(phoneParts.value.camera, isFalse);
    phoneParts.value = PhoneParts.all;
    await loadPhoneParts();
    expect(phoneParts.value.mic, isFalse);
    expect(phoneParts.value.camera, isFalse);
  });

  testWidgets('the settings page saves when to listen for "Hey Kevin"', (
    t,
  ) async {
    fakePhoneStorage(t);
    final phone = FakeWakeWordPhone(t);
    await openWakeWordSettings(t);
    expect(find.textContaining('Kevin listens only after'), findsOneWidget);

    await t.tap(find.text('Charging'));
    await t.pumpAndSettle();
    expect(phone.mode, 'charging');
    expect(find.textContaining('on a charger or a dock'), findsOneWidget);

    await t.tap(find.text('Always'));
    await t.pumpAndSettle();
    expect(phone.mode, 'always');

    await t.tap(find.text('Off'));
    await t.pumpAndSettle();
    expect(phone.mode, 'off');
  });

  testWidgets('"Hey Kevin" asks to make Kevin the assistant first', (t) async {
    fakePhoneStorage(t);
    final phone = FakeWakeWordPhone(t)..isAssistant = false;
    await openWakeWordSettings(t);
    expect(find.text('Choose the assistant'), findsNothing);
    await t.tap(find.text('Always'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Choose the assistant'));
    await t.tap(find.text('Choose the assistant'));
    await t.pumpAndSettle();
    expect(phone.assistantPageOpened, isTrue);
  });

  testWidgets('"Hey Kevin" is not offered before Android 12', (t) async {
    fakePhoneStorage(t);
    FakeWakeWordPhone(t).isSupported = false;
    await openWakeWordSettings(t);
    expect(find.text('Microphone'), findsOneWidget);
    expect(find.text('Listen for "Hey Kevin"'), findsNothing);
  });

  testWidgets('"Hey Kevin" stays off without the microphone permission', (
    t,
  ) async {
    fakePhoneStorage(t);
    final phone = FakeWakeWordPhone(t);
    await openWakeWordSettings(t, microphone: NoMicrophone());
    await t.tap(find.text('Always'));
    await t.pumpAndSettle();
    expect(phone.mode, 'off');
    expect(find.textContaining('Allow the microphone'), findsOneWidget);
  });

  testWidgets('turning the microphone on asks for it when "Hey Kevin" is on', (
    t,
  ) async {
    fakePhoneStorage(t);
    FakeWakeWordPhone(t);
    addTearDown(() => phoneParts.value = PhoneParts.all);
    phoneParts.value = const PhoneParts(mic: false, camera: true);
    await openWakeWordSettings(t, microphone: NoMicrophone());
    await t.tap(find.text('Always'));
    await t.pumpAndSettle();
    expect(find.textContaining('Allow the microphone'), findsNothing);

    await t.tap(find.text('Microphone'));
    await t.pumpAndSettle();
    expect(find.textContaining('Allow the microphone'), findsOneWidget);
  });

  testWidgets('the "Hey Kevin" card shows how close the last try came', (
    t,
  ) async {
    fakePhoneStorage(t);
    final phone = FakeWakeWordPhone(t);
    await openWakeWordSettings(t);
    await t.tap(find.text('Always'));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.text('Kevin is not listening now.'), findsOneWidget);

    phone.hears(closestMatch: 0.62);
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    phone.hears(closestMatch: 0.1);
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.textContaining('10 seconds: 62%'), findsOneWidget);

    phone.hears(closestMatch: 0, hasSound: false);
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.textContaining('hears nothing at all'), findsOneWidget);
  });

  testWidgets('the Chats button opens the list of chats', (t) async {
    await t.pumpWidget(app(HomeScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Chats'));
    await t.pumpAndSettle();
    expect(find.text('Dinner ideas'), findsOneWidget);
  });

  testWidgets('an expired login closes the screen on top of the home screen', (
    t,
  ) async {
    var out = false;
    final api = FakeApi();
    await t.pumpWidget(
      app(HomeScreen(api: api, onSignedOut: () => out = true)),
    );
    await t.pumpAndSettle();
    api.expired = true;
    await t.tap(find.byTooltip('Chats'));
    await t.pumpAndSettle();
    expect(out, isTrue);
    expect(find.text('Ask Kevin anything'), findsOneWidget);
  });

  testWidgets('"Ask Kevin anything" opens a new chat', (t) async {
    // A phone-shaped screen: on the default test screen the bottom bar
    // covers the button.
    t.view.physicalSize = const Size(400, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(HomeScreen(api: FakeApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.tap(find.text('Ask Kevin anything'));
    await t.pumpAndSettle();
    expect(find.byType(ChatScreen), findsOneWidget);
    expect(find.text('Message Kevin'), findsOneWidget);
  });

  testWidgets('a picture opens alone and can be saved and shared', (t) async {
    final saved = <String>[], shared = <String>[];
    final keep = (PictureDevice.save, PictureDevice.share);
    PictureDevice.save = (bytes, name) async => saved.add(name);
    PictureDevice.share = (bytes, name, mime) async =>
        shared.add('$name $mime');
    addTearDown(() {
      PictureDevice.save = keep.$1;
      PictureDevice.share = keep.$2;
    });

    final api = FakeApi();
    api.store['c1']!.add(
      Message(
        id: 'm9',
        fromUser: false,
        text: 'Here is your picture.',
        tools: const [],
        pictures: const ['/images/a.png'],
        failed: false,
      ),
    );
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    // A test has no server, so the small picture in the chat cannot load;
    // the tap works on its place all the same.
    await t.tap(find.text('(picture could not be loaded)'));
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Save'));
    await t.pumpAndSettle();
    expect(saved.single, matches(r'^kevin-\d{8}-\d{6}\.png$'));
    expect(find.text('Saved to your pictures'), findsOneWidget);

    await t.tap(find.byTooltip('Share'));
    await t.pumpAndSettle();
    expect(shared.single, endsWith('.png image/png'));
  });

  testWidgets('a picture can be saved from the chat, without opening it', (
    t,
  ) async {
    final saved = <String>[];
    final keep = PictureDevice.save;
    PictureDevice.save = (bytes, name) async => saved.add(name);
    addTearDown(() => PictureDevice.save = keep);
    final api = FakeApi();
    api.store['c1']!.add(
      Message(
        id: 'm9',
        fromUser: false,
        text: '',
        tools: const [],
        pictures: const ['/images/a.png'],
        failed: false,
      ),
    );
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(saved.single, endsWith('.png'));
    expect(find.text('Saved to your pictures'), findsOneWidget);
  });

  testWidgets('a clip can be opened, saved and shared', (t) async {
    const clip = '/videos/0123456789abcdef0123456789abcdef/kevin_00001_.mp4';
    final saved = <String>[], shared = <String>[];
    final keep = (VideoDevice.keep, VideoDevice.save, VideoDevice.share);
    VideoDevice.canPlay = false; // a test has no player
    VideoDevice.keep = (bytes, name) async => '/tmp/$name';
    VideoDevice.save = (file) async => saved.add(file);
    VideoDevice.share = (file, name) async => shared.add(name);
    addTearDown(() {
      VideoDevice.canPlay = true;
      VideoDevice.keep = keep.$1;
      VideoDevice.save = keep.$2;
      VideoDevice.share = keep.$3;
    });
    final api = FakeApi();
    api.store['c1']!.add(
      Message(
        id: 'm9',
        fromUser: false,
        text: 'Here is your video.',
        tools: const ['images'],
        pictures: const ['/images/frame.jpg'],
        failed: false,
        videos: const [clip],
      ),
    );
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();

    // From the chat, without opening it.
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(api.fetched, [clip]);
    expect(saved.single, matches(r'^/tmp/kevin-\d{8}-\d{6}\.mp4$'));
    expect(find.text('Saved to your videos'), findsOneWidget);

    // Opened: the same two actions are at the top.
    await t.tap(find.byTooltip('Play the video'));
    await t.pumpAndSettle();
    expect(find.byType(VideoScreen), findsOneWidget);
    await t.tap(find.byTooltip('Share'));
    await t.pumpAndSettle();
    expect(shared.single, endsWith('.mp4'));
  });

  void quickWait() {
    final keep = (ChatScreen.askEvery, ChatScreen.patience);
    ChatScreen.askEvery = const Duration(milliseconds: 10);
    addTearDown(() {
      ChatScreen.askEvery = keep.$1;
      ChatScreen.patience = keep.$2;
    });
  }

  testWidgets('a broken connection while Kevin works does not end the wait', (
    t,
  ) async {
    quickWait();
    final api = FakeApi()
      ..busyReads = 2
      ..brokenReads = 3; // the app was in the background
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Make a video');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(find.text('Reply to: Make a video'), findsOneWidget);
    expect(find.textContaining('cannot reach'), findsNothing);
  });

  testWidgets('a failed reply says so when the wait ends', (t) async {
    quickWait();
    final api = FakeApi();
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Soup.'), findsOneWidget);
    expect(find.text('Kevin could not answer.'), findsNothing);
    // From now on, as after a model error: the server says "working" a few
    // times, then the reply is saved as failed.
    api
      ..failReplies = true
      ..busyReads = 3;
    await t.enterText(find.byType(TextField), 'Draw a dog');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump();
    expect(find.byType(ThinkingWords), findsOneWidget);
    await t.pumpAndSettle();
    expect(
      api.busyReads,
      0,
      reason: 'the wait asked until the server was done',
    );
    expect(find.text('Kevin could not answer.'), findsOneWidget);
    expect(find.byType(ThinkingWords), findsNothing);
  });

  testWidgets('a long silence while the app is in front is still told', (
    t,
  ) async {
    quickWait();
    ChatScreen.patience = Duration.zero;
    final api = FakeApi()..brokenReads = 1000;
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Hello');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(find.text('The app cannot reach the server.'), findsOneWidget);
  });

  testWidgets('a chat that is still working shows Kevin thinking, then the '
      'reply', (t) async {
    quickWait();
    final api = FakeApi()..busyReads = 3;
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pump();
    await t.pump();
    await t.pump();
    expect(find.text('Kevin thinks...'), findsOneWidget);
    // The one round button is there: "send" or the microphone.
    expect(find.byType(RoundButton), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.text('Kevin thinks...'), findsNothing);
    expect(find.text('Soup.'), findsOneWidget);
  });

  testWidgets('coming back to the app reads the chat again', (t) async {
    quickWait();
    final api = FakeApi();
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    // Kevin finished while the app was in the background.
    api.store['c1']!.add(FakeApi._msg('m3', false, 'Your video is ready.'));
    // The steps a phone goes through: away, then back.
    for (final step in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(step);
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(find.text('Your video is ready.'), findsOneWidget);
  });

  testWidgets('Kevin does many things while he thinks, and stops with the '
      'screen', (t) async {
    KevinAvatar.live = true;
    addTearDown(() => KevinAvatar.live = false);
    await t.pumpWidget(
      app(
        const Scaffold(
          body: Column(children: [KevinThinking(), ThinkingWords()]),
        ),
      ),
    );
    expect(find.text('Kevin thinks...'), findsOneWidget);
    final seen = <KevinMove>{};
    for (var s = 0; s < 32; s++) {
      await t.pump(const Duration(seconds: 1));
      seen.add(t.widget<KevinAvatar>(find.byType(KevinAvatar)).move);
    }
    expect(seen, containsAll(KevinThinking.beats.map((b) => b.$1).toSet()));
    expect(seen.length, 7);
    expect(find.textContaining('take a minute'), findsOneWidget);
    // Taken off the screen: no timer may be left behind.
    await t.pumpWidget(app(const SizedBox()));
  });

  test('the words change with the time Kevin needs', () {
    expect(ThinkingWords.at(0), 'Kevin thinks...');
    expect(ThinkingWords.at(10), 'Kevin works on it...');
    expect(ThinkingWords.at(40), contains('take a minute'));
    expect(ThinkingWords.at(200), 'Almost there...');
  });

  test('an errand gets a picture from its words', () {
    expect(errandLook('Tell you when rain is near').$1, Icons.cloud);
    expect(errandLook('Tell you when the price is below 40').$1, Icons.sell);
    expect(errandLook('Remind you tomorrow at 5').$1, Icons.event);
    expect(errandLook('Tell you when this page changes').$1, Icons.article);
  });

  test('a picture gets a name with the date and the right ending', () {
    final at = DateTime(2026, 11, 14, 19, 30, 5);
    expect(pictureName(FakeApi.pixel, at), 'kevin-20261114-193005.png');
    expect(
      pictureName(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]), at),
      'kevin-20261114-193005.jpg',
    );
  });

  testWidgets('Kevin can be drawn in every move and from every side', (
    t,
  ) async {
    for (final move in KevinMove.values) {
      for (final turn in [0.0, 1.05, 3.14159, -1.05]) {
        await t.pumpWidget(
          app(
            Center(
              child: KevinAvatar(size: 120, move: move, turn: turn),
            ),
          ),
        );
        await t.pumpWidget(
          MaterialApp(
            theme: KevinApp.theme(Brightness.dark),
            home: Center(child: KevinAvatar(size: 40, move: move)),
          ),
        );
        expect(t.takeException(), isNull);
      }
    }
  });

  testWidgets('a moving Kevin runs and stops with its screen', (t) async {
    KevinAvatar.live = true;
    addTearDown(() => KevinAvatar.live = false);
    await t.pumpWidget(
      app(const Center(child: KevinAvatar(size: 120, move: KevinMove.cheer))),
    );
    for (var i = 0; i < 90; i++) {
      await t.pump(const Duration(milliseconds: 33)); // 3 s: cheer, then idle
    }
    expect(t.takeException(), isNull);
    await t.pumpWidget(app(const SizedBox())); // the ticker must be gone
    await t.pump(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
  });
}
