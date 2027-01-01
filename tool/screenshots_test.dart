// Pictures of the real screens, with a fake server. Not part of the test
// suite: run it by hand to look at a design change.
//
//   flutter test tool/screenshots_test.dart --update-goldens
//
// The pictures land in tool/shots/ (git-ignored).
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/brief_screen.dart';
import 'package:kevin/demo_api.dart';
import 'package:kevin/document.dart';
import 'package:kevin/errands.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:kevin/settings.dart';
import 'package:kevin/shared.dart';
import 'package:kevin/stage.dart';
import 'package:kevin/voice.dart';
import 'package:kevin/weather_card.dart';

import '../test/brief_test.dart' as brief show BriefHome, now;
import '../test/screens_test.dart' show FakeApi;
import '../test/voice_test.dart' show FakeVoice;
import '../test/weather_card_test.dart' show dayForm, hourForm;

Future<void> _font(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) return;
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.view(file.readAsBytesSync().buffer)));
  await loader.load();
}

void main() {
  setUpAll(() async {
    KevinAvatar.live = false;
    final root = Platform.environment['FLUTTER_ROOT'] ?? '/sdks/flutter';
    final fonts = '$root/bin/cache/artifacts/material_fonts';
    // A test does not load the app's fonts by itself.
    await _font('Nunito', 'assets/fonts/Nunito.ttf');
    await _font('MaterialIcons', '$fonts/MaterialIcons-Regular.otf');
  });

  Future<void> shot(
    WidgetTester t,
    String name,
    Widget home, {
    Brightness mode = Brightness.light,
    Size size = const Size(390, 780),
    double ratio = 2,
  }) async {
    t.view.physicalSize = size * ratio;
    t.view.devicePixelRatio = ratio;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: KevinApp.theme(mode),
        home: home,
      ),
    );
    await t.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('shots/$name.png'),
    );
  }

  testWidgets('home', (t) async {
    await shot(t, 'home', HomeScreen(api: FakeApi(), onSignedOut: () {}));
  });
  testWidgets('home dark', (t) async {
    await shot(
      t,
      'home-dark',
      HomeScreen(api: FakeApi(), onSignedOut: () {}),
      mode: Brightness.dark,
    );
  });
  testWidgets('brief', (t) async {
    for (final mode in Brightness.values) {
      await shot(
        t,
        'brief-${mode.name}',
        BriefScreen(
          key: ValueKey(mode),
          api: brief.BriefHome(),
          onSignedOut: () {},
          now: () => brief.now,
        ),
        mode: mode,
        size: const Size(390, 1180),
      );
    }
  });
  testWidgets('home with a brief', (t) async {
    await shot(t, 'home-brief', HomeScreen(api: DemoApi(), onSignedOut: () {}));
  });
  testWidgets('chat', (t) async {
    final api = FakeApi();
    await shot(
      t,
      'chat',
      ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
    );
  });
  testWidgets('files', (t) async {
    final api = FakeApi();
    api.store['c1'] = [
      Message(
        id: 'ask',
        fromUser: true,
        text: 'When does the lease end?',
        tools: const [],
        pictures: const [],
        documents: const ['Lease 2027.pdf'],
        failed: false,
      ),
      Message(
        id: 'answer',
        fromUser: false,
        text: 'It ends on July 31, 2027.',
        tools: const [],
        pictures: const [],
        failed: false,
      ),
    ];
    final files = PickedFiles(
      documents: [
        Document(
          'Menu for the school year.pdf',
          'application/pdf',
          Uint8List(1),
        ),
        Document('Prices.xlsx', 'text/csv', Uint8List(1)),
      ],
    );
    for (final mode in Brightness.values) {
      await shot(
        t,
        'files-${mode.name}',
        ChatScreen(
          key: ValueKey(mode),
          api: api,
          conversation: api.chats.first,
          shared: SharedContent(
            text: 'https://news.example/school-lunch',
            files: files,
          ),
          onSignedOut: () {},
        ),
        mode: mode,
      );
    }
    await t.tap(find.byTooltip('Send Kevin photos or files'));
    await t.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('shots/files-menu.png'),
    );
  });
  testWidgets('weather', (t) async {
    for (final (name, form, words) in [
      (
        'today',
        hourForm(),
        "Today's forecast for Ankeny is sunny, with a high of 18°F and a "
            'low of 13°F.',
      ),
      (
        'week',
        dayForm(7),
        'It stays cold through Sunday, and snow is most likely then.',
      ),
    ]) {
      final api = FakeApi();
      final chat = api.chats.first;
      api.store[chat.id] = [
        Message(
          id: 'ask',
          fromUser: true,
          text: name == 'today'
              ? "What's the weather today?"
              : 'What is the 7-day forecast?',
          tools: const [],
          pictures: const [],
          failed: false,
        ),
        Message(
          id: 'answer',
          fromUser: false,
          text: words,
          tools: const ['weather'],
          pictures: const [],
          failed: false,
          weather: weatherCard(jsonEncode(form)),
        ),
      ];
      for (final mode in Brightness.values) {
        await shot(
          t,
          'weather-$name-${mode.name}',
          ChatScreen(
            key: ValueKey('$name-$mode'),
            api: api,
            conversation: chat,
            onSignedOut: () {},
          ),
          mode: mode,
        );
      }
    }
  });
  testWidgets('errands', (t) async {
    await shot(
      t,
      'errands',
      WatchScreen(api: FakeApi(), onSignedOut: () {}, onAsk: () {}),
    );
  });
  testWidgets('diary', (t) async {
    await shot(
      t,
      'diary',
      WatchScreen(
        api: FakeApi(),
        onSignedOut: () {},
        onAsk: () {},
        diary: true,
      ),
    );
  });
  testWidgets('settings', (t) async {
    appVersion = () async => '3.7.0';
    final api = FakeApi()..muted.addAll(['picnic', 'rain']);
    await shot(
      t,
      'settings',
      SettingsScreen(api: api, onSignedOut: () {}),
      size: const Size(390, 1300),
    );
    await shot(
      t,
      'settings-dark',
      SettingsScreen(api: api, onSignedOut: () {}),
      mode: Brightness.dark,
    );
    looks.value = const Looks(ThemeMode.system, 1.2);
    addTearDown(() => looks.value = Looks.standard);
    await shot(
      t,
      'settings-large',
      Builder(
        builder: (c) =>
            withTextSize(c, SettingsScreen(api: api, onSignedOut: () {})),
      ),
    );
  });
  testWidgets('chats', (t) async {
    await shot(t, 'chats', ChatsScreen(api: FakeApi(), onSignedOut: () {}));
  });
  testWidgets('thinking', (t) async {
    await shot(
      t,
      'thinking',
      Scaffold(
        body: Center(
          child: Wrap(
            spacing: 8,
            runSpacing: 24,
            children: const [
              KevinAvatar(size: 180, move: KevinMove.think, shadow: false),
              KevinAvatar(size: 180, move: KevinMove.drum, shadow: false),
              KevinAvatar(size: 180, move: KevinMove.stretch, shadow: false),
              KevinAvatar(size: 180, move: KevinMove.hop),
              KevinAvatar(size: 180, move: KevinMove.dance, shadow: false),
              KevinAvatar(
                size: 180,
                move: KevinMove.idle,
                turn: 0.9,
                shadow: false,
              ),
            ],
          ),
        ),
      ),
    );
  });

  /// Many hills in one picture, each with one moment of one act.
  Future<void> sheet(
    WidgetTester t,
    String name,
    List<(String, Act?, double, int)> rows, {
    Brightness mode = Brightness.light,
    List<WeatherSky?> weather = const [],
  }) async {
    t.view.physicalSize = Size(1170, 330.0 * (rows.length / 3).ceil());
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: KevinApp.theme(mode),
        home: Scaffold(
          body: Wrap(
            children: [
              for (final (i, (label, act, u, hour)) in rows.indexed)
                SizedBox(
                  width: 390,
                  height: 330,
                  child: Column(
                    children: [
                      KevinStage(
                        hello: 'Good morning!\nNothing waits for you.',
                        move: KevinMove.idle,
                        frozen: act == null ? null : (act, u),
                        weather: i < weather.length && weather[i] != null
                            ? Weather(weather[i]!)
                            : null,
                        at: DateTime(2026, 11, 15, hour),
                      ),
                      SizedBox(height: 30, child: Center(child: Text(label))),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('shots/$name.png'),
    );
  }

  testWidgets('stage: sky and normal acts', (t) async {
    await sheet(t, 'stage-normal', const [
      ('sky 06:30', null, 0, 6),
      ('sky 12:00', null, 0, 12),
      ('sky 18:00', null, 0, 18),
      ('sky 23:00', null, 0, 23),
      ('stroll', Act.stroll, 0.5, 10),
      ('nap', Act.nap, 0.5, 14),
      ('juggle', Act.juggle, 0.4, 12),
      ('peek', Act.peek, 0.6, 15),
      ('spin', Act.spin, 0.58, 9),
      ('bird', Act.bird, 0.3, 11),
      ('butterfly', Act.butterfly, 0.3, 13),
      ('shooting star', Act.shootingStar, 0.3, 22),
    ]);
  });
  testWidgets('stage: weather', (t) async {
    await sheet(
      t,
      'stage-weather',
      const [
        ('cloudy', null, 0, 12),
        ('rain', null, 0, 12),
        ('storm', null, 0, 15),
        ('snow', null, 0, 12),
        ('fog', null, 0, 8),
        ('wind', null, 0, 12),
        ('rain at night', null, 0, 23),
        ('snow at night', null, 0, 23),
        ('rain: splash', Act.splash, 0.5, 12),
        ('snow: snowman', Act.snowman, 0.85, 12),
        ('rain: stroll', Act.stroll, 0.5, 18),
        ('rain: pie', Act.pie, 0.8, 12),
      ],
      weather: const [
        WeatherSky.cloudy,
        WeatherSky.rain,
        WeatherSky.storm,
        WeatherSky.snow,
        WeatherSky.fog,
        WeatherSky.wind,
        WeatherSky.rain,
        WeatherSky.snow,
        WeatherSky.rain,
        WeatherSky.snow,
        WeatherSky.rain,
        WeatherSky.rain,
      ],
    );
  });
  testWidgets('stage: dark theme', (t) async {
    await sheet(t, 'stage-dark', const [
      ('dark 12:00', null, 0, 12),
      ('dark 18:00', null, 0, 18),
      ('dark 23:00', null, 0, 23),
      ('dark snow', Act.snow, 0.5, 12),
      ('dark risen', Act.easterRisen, 0.6, 7),
      ('dark fireworks', Act.newYearFireworks, 0.3, 23),
    ], mode: Brightness.dark);
  });
  testWidgets('stage: holidays 1', (t) async {
    await sheet(t, 'stage-holidays-1', const [
      ('New Year: fireworks', Act.newYearFireworks, 0.3, 23),
      ('New Year: confetti', Act.newYearConfetti, 0.5, 12),
      ('New Year: count', Act.newYearCount, 0.8, 23),
      ('Valentine: hearts', Act.valentineHearts, 0.5, 12),
      ('Valentine: hug', Act.valentineHug, 0.5, 12),
      ('Valentine: kiss', Act.valentineKiss, 0.55, 12),
      ('St. Patrick: clover', Act.cloverFind, 0.2, 12),
      ('St. Patrick: clover found', Act.cloverFind, 0.6, 12),
      ('St. Patrick: rainbow', Act.rainbow, 0.6, 12),
      ('St. Patrick: gold', Act.goldCoins, 0.4, 12),
      ('Easter: stone starts', Act.easterStone, 0.1, 7),
      ('Easter: he runs', Act.easterStone, 0.3, 7),
      ('Easter: he comes back', Act.easterStone, 0.95, 7),
      ('Easter: risen', Act.easterRisen, 0.6, 7),
      ('Easter: eggs', Act.easterEggs, 0.72, 12),
    ]);
  });
  testWidgets('stage: holidays 2', (t) async {
    await sheet(t, 'stage-holidays-2', const [
      ('July 4: fireworks', Act.julyFireworks, 0.3, 23),
      ('July 4: sparkler', Act.sparkler, 0.5, 23),
      ('July 4: march', Act.march, 0.2, 12),
      ('Halloween: ghost', Act.ghost, 0.4, 18),
      ('Halloween: pumpkin', Act.pumpkin, 0.7, 23),
      ('Halloween: bat', Act.bat, 0.3, 18),
      ('Thanksgiving: pie', Act.pie, 0.8, 12),
      ('Thanksgiving: leaves', Act.leaves, 0.8, 12),
      ('Thanksgiving: turkey', Act.turkey, 0.25, 12),
      ('Christmas: snow', Act.snow, 0.5, 12),
      ('Christmas: tree', Act.tree, 0.88, 18),
      ('Christmas: present', Act.present, 0.7, 12),
      ('Easter: eggs start', Act.easterEggs, 0.1, 12),
      ('Easter: risen', Act.easterRisen, 0.6, 7),
      ('St. Patrick: clover', Act.cloverFind, 0.2, 12),
    ]);
  });
  testWidgets('voice: listening, then Kevin talks', (t) async {
    final phone = FakeVoice()..hold = true;
    VoiceScreen.device = () => phone;
    VoiceScreen.askEvery = const Duration(milliseconds: 10);
    addTearDown(() => VoiceScreen.device = PhoneVoice.new);
    final api = FakeApi()..heardQueue.add('What is the weather today?');
    await shot(t, 'voice-listen', VoiceScreen(api: api, onSignedOut: () {}));
    phone.speak();
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('shots/voice-talk.png'),
    );
  });
  testWidgets('voice: no microphone', (t) async {
    final phone = FakeVoice()..mic = false;
    VoiceScreen.device = () => phone;
    addTearDown(() => VoiceScreen.device = PhoneVoice.new);
    await shot(
      t,
      'voice-no-mic',
      VoiceScreen(api: FakeApi(), onSignedOut: () {}),
    );
  });
  // A Pixel Tablet: 2560 x 1600 dots, which is 1280 x 800 for the app.
  const wide = Size(1280, 800), tall = Size(800, 1280);
  for (final (side, size) in [('wide', wide), ('tall', tall)]) {
    testWidgets('tablet $side: home', (t) async {
      final api = FakeApi()
        ..sky = const Weather(WeatherSky.clear, temp: 51, text: 'Mostly Sunny');
      await shot(
        t,
        'tablet-$side-home',
        HomeScreen(api: api, onSignedOut: () {}),
        size: size,
        ratio: 1,
      );
    });
    testWidgets('tablet $side: chat', (t) async {
      final api = FakeApi();
      await shot(
        t,
        'tablet-$side-chat',
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
        size: size,
        ratio: 1,
      );
    });
    testWidgets('tablet $side: chats', (t) async {
      await shot(
        t,
        'tablet-$side-chats',
        ChatsScreen(api: FakeApi(), onSignedOut: () {}),
        size: size,
        ratio: 1,
      );
    });
    testWidgets('tablet $side: errands', (t) async {
      await shot(
        t,
        'tablet-$side-errands',
        WatchScreen(api: FakeApi(), onSignedOut: () {}, onAsk: () {}),
        size: size,
        ratio: 1,
      );
    });
    testWidgets('tablet $side: login', (t) async {
      await shot(
        t,
        'tablet-$side-login',
        LoginScreen(
          api: FakeApi()..refreshCookie = null,
          onDone: () {},
          onChangeServer: () {},
        ),
        size: size,
        ratio: 1,
      );
    });
  }
  testWidgets('login', (t) async {
    await shot(
      t,
      'login',
      LoginScreen(
        api: FakeApi()..refreshCookie = null,
        onDone: () {},
        onChangeServer: () {},
      ),
    );
  });
}
