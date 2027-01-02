// The spoken talk with Kevin: where a sentence starts and ends, and the
// round of listen, think and talk, with a fake microphone and speaker.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/app_card.dart';
import 'package:kevin/app_card_view.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/live_eye.dart';
import 'package:kevin/main.dart';
import 'package:kevin/music.dart';
import 'package:kevin/phone_numbers.dart';
import 'package:kevin/photo.dart';
import 'package:kevin/screen_look.dart';
import 'package:kevin/settings.dart';
import 'package:kevin/voice.dart';

import 'screens_test.dart' show FakeApi, fakePhoneStorage;
import 'weather_card_test.dart' show hourForm;

/// [ms] of sound that is as loud as [height] (0 = no sound at all).
Uint8List sound(int ms, [int height = 0]) {
  final data = ByteData(Ear.rate * ms ~/ 1000 * 2);
  for (var i = 0; i < data.lengthInBytes ~/ 2; i++) {
    data.setInt16(i * 2, i.isEven ? height : -height, Endian.little);
  }
  return data.buffer.asUint8List();
}

Uint8List join(List<Uint8List> parts) =>
    (BytesBuilder()..add([for (final p in parts) ...p])).takeBytes();

/// Gives [all] to the ear in parts of [size] bytes. -> the sentences found.
List<Uint8List> feed(Ear ear, Uint8List all, [int size = 1024]) => [
  for (var at = 0; at < all.length; at += size)
    ear.hear(
      Uint8List.sublistView(
        all,
        at,
        at + size > all.length ? all.length : at + size,
      ),
    ),
].whereType<Uint8List>().toList();

class FakeVoice implements VoiceDevice {
  bool mic = true, hold = false, disposed = false, noSound = false;
  int listens = 0, cuts = 0, stops = 0, asks = 0;

  /// How often the microphone turned on to hear a person over Kevin.
  int listensOverKevin = 0;
  final played = <String>[];
  StreamController<Uint8List>? _sound;
  Completer<void>? _playing;

  /// A person says one sentence into the microphone: [loud] ms of talk, then
  /// [after] ms of quiet.
  void speak({int loud = 700, int after = 1100}) {
    _sound!.add(sound(400));
    _sound!.add(sound(loud, 8000));
    _sound!.add(sound(after));
  }

  /// Kevin's own voice in the microphone, while the Ear learns how loud it is.
  void echo() => _sound!.add(sound(1000, 1000));

  void quietRoom() => _sound!.add(sound(1500));

  /// A person starts to talk, and has not finished.
  void startTalking() => _sound!.add(sound(400, 8000));
  void stopTalking() => _sound!.add(sound(1100));

  @override
  Future<bool> allowed() async {
    asks++;
    return mic;
  }

  @override
  Future<Stream<Uint8List>> listen({bool whileKevinTalks = false}) async {
    if (whileKevinTalks) {
      listensOverKevin++;
    } else {
      listens++;
    }
    return (_sound = StreamController<Uint8List>()).stream;
  }

  /// When set, turning the microphone off waits for it.
  Completer<void>? stopGate;

  @override
  Future<void> stopListening() async {
    stops++;
    final gate = stopGate;
    if (gate != null) await gate.future;
    unawaited(_sound?.close());
  }

  @override
  Future<void> play(Uint8List wav) async {
    if (noSound) throw StateError('the phone cannot play this');
    played.add(utf8.decode(wav));
    if (hold) await (_playing = Completer<void>()).future;
  }

  @override
  Future<void> stopPlaying() async {
    cuts++;
    if (!(_playing?.isCompleted ?? true)) _playing!.complete();
  }

  @override
  void dispose() => disposed = true;
}

/// A camera that gives the frames in [frames], one each time, then none.
class FakeEye implements LiveEye {
  String? refuse; // the words when the camera cannot start
  String? flipRefuse; // the words when the other camera cannot start
  bool flipKills = false; // and the first camera does not come back
  @override
  bool on = false;
  int starts = 0, flips = 0;
  final frames = <Photo?>[];

  @override
  Future<String?> start() async {
    starts++;
    if (refuse == null) on = true;
    return refuse;
  }

  @override
  Widget view() => const SizedBox(width: 300, height: 200, key: Key('eye'));

  @override
  Future<String?> flip() async {
    flips++;
    if (flipRefuse != null && flipKills) on = false;
    return flipRefuse;
  }

  @override
  Future<Photo?> frame() async => frames.isEmpty ? null : frames.removeAt(0);

  @override
  Future<void> stop() async => on = false;
}

void main() {
  group('the ear', () {
    test('for a voice, a pause of a second does not end the sentence', () {
      final ear = Ear(endMs: 2000);
      expect(
        feed(
          ear,
          join([sound(400), sound(700, 8000), sound(1100), sound(1500, 8000)]),
        ),
        isEmpty,
      );
      expect(ear.talking, isTrue);
      expect(feed(ear, sound(2100)), hasLength(1));
      expect(ear.lastTalkMs, inInclusiveRange(2200, 2400));
    });

    test('a quiet room is not a sentence', () {
      final ear = Ear();
      expect(feed(ear, sound(5000)), isEmpty);
      expect(ear.talking, isFalse);
      expect(ear.level, 0);
    });

    test('a sentence starts with sound and ends after a second of quiet', () {
      final ear = Ear();
      expect(feed(ear, join([sound(400), sound(700, 8000)])), isEmpty);
      expect(ear.talking, isTrue);
      expect(ear.level, greaterThan(0.9));
      final got = feed(ear, sound(1100));
      expect(got, hasLength(1));
      expect(ear.talking, isFalse);
      final wav = got.single;
      expect(utf8.decode(wav.sublist(0, 4)), 'RIFF');
      final head = ByteData.sublistView(wav);
      expect(head.getUint32(24, Endian.little), 16000);
      expect(head.getUint16(22, Endian.little), 1);
      expect(head.getUint16(34, Endian.little), 16);
      expect(head.getUint32(40, Endian.little), wav.length - 44);
      // A little before the words, the words, and the second of quiet.
      final ms = (wav.length - 44) / 2 / 16;
      expect(ms, inInclusiveRange(1700, 2100));
    });

    test('a pause in the middle of a sentence does not end it', () {
      final ear = Ear();
      final got = feed(
        ear,
        join([
          sound(400),
          sound(500, 8000),
          sound(600),
          sound(500, 8000),
          sound(1100),
        ]),
      );
      expect(got, hasLength(1));
    });

    test('a click or a cough is not a sentence', () {
      expect(
        feed(Ear(), join([sound(400), sound(60, 9000), sound(2000)])),
        isEmpty,
      );
      expect(
        feed(Ear(), join([sound(400), sound(200, 9000), sound(2000)])),
        isEmpty,
      );
    });

    test('a room that is loud all the time is not a person who talks', () {
      final ear = Ear();
      expect(feed(ear, sound(6000, 1200)), isEmpty);
      expect(ear.talking, isFalse);
      // A voice over that noise is still heard.
      final got = feed(ear, join([sound(800, 9000), sound(1100, 1200)]));
      expect(got, hasLength(1));
    });

    test('the size of the parts from the microphone does not matter', () {
      final all = join([sound(400), sound(700, 8000), sound(1100)]);
      final a = feed(Ear(), all, 1024), b = feed(Ear(), all, 333);
      expect(a.single, b.single);
    });

    test('a person who never stops is cut after 30 seconds', () {
      final got = feed(Ear(), join([sound(400), sound(31000, 8000)]));
      expect(got, hasLength(1));
      expect((got.single.length - 44) / 2 / 16, lessThan(30500));
    });

    test('two sentences come out as two', () {
      final one = [sound(400), sound(700, 8000), sound(1100)];
      expect(feed(Ear(), join([...one, ...one])), hasLength(2));
    });
  });

  group('the ear, while Kevin talks', () {
    Ear overKevin() => Ear.whileKevinTalks(roomLoudness: 100);

    test('his own voice from the loudspeaker is not a person', () {
      final ear = overKevin();
      feed(ear, join([sound(1000, 2000), sound(800), sound(3000, 3000)]));
      expect(ear.talking, isFalse);
    });

    test('a person who is clearly louder is heard, to the end', () {
      final ear = overKevin();
      feed(ear, join([sound(1500, 2000), sound(300, 8000)]));
      expect(ear.talking, isTrue);
      // Kevin is silent now, so softer words belong to the sentence too.
      feed(ear, sound(600, 1500));
      expect(ear.talking, isTrue);
      expect(feed(ear, sound(1100)), hasLength(1));
      expect(ear.lastTalkMs, greaterThan(800));
    });

    test('a short loud sound does not stop him', () {
      final ear = overKevin();
      feed(ear, join([sound(1500, 1000), sound(160, 9000), sound(500)]));
      expect(ear.talking, isFalse);
    });
  });

  test('"stop" over Kevin only makes him quiet', () {
    for (final yes in ['Stop.', 'Stop, Kevin!', 'Be quiet', 'Wait...']) {
      expect(saysBeQuiet(yes), isTrue, reason: yes);
    }
    for (final no in ['Stop the timer', 'Goodbye', 'Wait, what time?']) {
      expect(saysBeQuiet(no), isFalse, reason: no);
    }
  });

  test("Kevin's own words are known by their order", () {
    const sentence = 'It is sunny on Friday, about 51 degrees.';
    expect(isKevinsOwnVoice('sunny on Friday', sentence), isTrue);
    expect(isKevinsOwnVoice('About 51', sentence), isTrue);
    expect(isKevinsOwnVoice('Is it sunny on Friday?', sentence), isFalse);
    expect(isKevinsOwnVoice('And Saturday?', sentence), isFalse);
  });

  test('an answer is said in parts, and a short part goes with the next', () {
    expect(
      sentences('Sure. It is sunny today, about 51 degrees. Take a coat!'),
      ['Sure. It is sunny today, about 51 degrees.', 'Take a coat!'],
    );
    expect(sentences('Yes.'), ['Yes.']);
    expect(sentences('  '), isEmpty);
    expect(
      sentences('Is it late? No, it is only five in the afternoon.\nGo!'),
      ['Is it late? No, it is only five in the afternoon.', 'Go!'],
    );
  });

  test('a failed reply ends the wait for an answer', () {
    Message reply(Map<String, dynamic> m) =>
        Message.fromJson({'messageId': 'r', 'isCreatedByUser': false, ...m});
    final asked = Message.fromJson({
      'messageId': 'q',
      'isCreatedByUser': true,
      'text': 'hi',
    });
    final failed = reply({
      'content': [
        {'type': 'error', 'error': 'An error occurred'},
      ],
    });
    final answered = reply({
      'content': [
        {'type': 'text', 'text': 'Hello.'},
      ],
    });
    expect(replyFailed([asked, failed]), isTrue);
    expect(replyFailed([asked, answered]), isFalse);
    expect(replyFailed([asked]), isFalse);
    expect(replyFailed([]), isFalse);
  });
  test('some words end the talk', () {
    for (final yes in ['Stop.', 'Goodbye, Kevin!', ' bye ', "That's all."]) {
      expect(saysGoodbye(yes), isTrue, reason: yes);
    }
    for (final no in ['Stop the timer', 'Say goodbye to Mom', 'Buy milk']) {
      expect(saysGoodbye(no), isFalse, reason: no);
    }
  });

  test('the note for a spoken answer is not shown in the chat', () {
    final m = Message.fromJson({
      'messageId': 'u1',
      'isCreatedByUser': true,
      'text': 'What is for dinner?\n\n$spokenHint',
    });
    expect(m.text, 'What is for dinner?');
  });

  group('the talk', () {
    late FakeApi api;
    late FakeVoice phone;
    var signedOut = 0;

    setUp(() {
      KevinAvatar.live = false;
      api = FakeApi();
      phone = FakeVoice();
      signedOut = 0;
      VoiceScreen.device = () => phone;
      VoiceScreen.askEvery = const Duration(milliseconds: 10);
    });
    tearDown(() {
      VoiceScreen.device = PhoneVoice.new;
      VoiceScreen.askEvery = const Duration(milliseconds: 700);
    });

    Future<void> open(WidgetTester t) async {
      // A tall screen: every card of the talk is on it at one time.
      t.view.physicalSize = const Size(800, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        VoiceScreen(api: api, onSignedOut: () => signedOut++),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
    }

    Future<void> say(WidgetTester t) async {
      phone.speak();
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
    }

    KevinAvatar kevin(WidgetTester t) => t.widget(find.byType(KevinAvatar));

    testWidgets('one round: listen, think, talk, listen again', (t) async {
      api.heardQueue.add('What is for dinner?');
      await open(t);
      expect(find.text('I listen. Talk to me.'), findsOneWidget);
      expect(kevin(t).move, KevinMove.listen);
      await say(t);
      expect(find.text('What is for dinner?'), findsOneWidget);
      expect(api.spokenSent, ['What is for dinner?']);
      expect(find.text('Reply to: What is for dinner?'), findsOneWidget);
      expect(phone.played, ['Reply to: What is for dinner?']);
      expect(phone.listens, 2);
      expect(find.text('I listen. Talk to me.'), findsOneWidget);
    });

    testWidgets('a failed reply says so at once, and listens again', (t) async {
      api.heardQueue.add('Draw a cat');
      api.failReplies = true;
      await open(t);
      await say(t);
      expect(api.spokenSent, ['Draw a cat']);
      expect(
        find.text('Kevin could not answer. Say it again.'),
        findsOneWidget,
      );
      expect(phone.played, isEmpty);
      expect(phone.listens, 2);
    });

    testWidgets('a quick ask is said at once, without the model', (t) async {
      api.heardQueue.add('Turn on the office lights');
      api.quickAnswers['Turn on the office lights'] = const QuickAnswer(
        'Done. I turned on the office lights.',
        'home',
      );
      await open(t);
      await say(t);
      expect(api.spokenSent, isEmpty);
      expect(phone.played, ['Done. I turned on the office lights.']);
      // A new talk has no chat yet, so there is nothing to save into.
      expect(api.quickSaved, isEmpty);
      expect(phone.listens, 2);
    });

    /// Puts a fake in place of the phone's apps. -> the steps it was given.
    List<MusicStep> recordSteps({String? problem}) {
      final ran = <MusicStep>[];
      final realRunMusic = runMusic;
      runMusic = (step) async {
        ran.add(step);
        return problem;
      };
      addTearDown(() => runMusic = realRunMusic);
      return ran;
    }

    void answerWithTimer() {
      api.heardQueue.add('Set a timer for 5 minutes');
      api.quickAnswers['Set a timer for 5 minutes'] = const QuickAnswer(
        'A timer of 5 minutes.',
        'clock',
        form: '{"device": "clock", "do": "timer", "seconds": 300}',
      );
    }

    testWidgets('a timer is set while Kevin still talks, and only once', (
      t,
    ) async {
      final ran = recordSteps();
      answerWithTimer();
      phone.hold = true;
      await open(t);
      await say(t);
      expect(api.spokenSent, isEmpty);
      expect(phone.played, ['A timer of 5 minutes.']);
      expect(phone.listens, 1); // he still talks
      expect(ran, [const MusicStep('timer', '', '300')]);
      await phone.stopPlaying(); // the end of the sound
      await t.pump(const Duration(milliseconds: 20));
      expect(phone.listens, 2);
      expect(ran, hasLength(1));
    });

    testWidgets('music still waits until Kevin has finished', (t) async {
      final ran = recordSteps();
      api.heardQueue.add('Pause the music');
      api.nextMusic = const [MusicStep('pause')];
      phone.hold = true;
      await open(t);
      await say(t);
      expect(phone.played, ['Reply to: Pause the music']);
      expect(ran, isEmpty);
      await phone.stopPlaying(); // the end of the sound
      await t.pump(const Duration(milliseconds: 20));
      expect(ran, [const MusicStep('pause')]);
    });

    testWidgets('a timer that was not set says so, also with no sound', (
      t,
    ) async {
      recordSteps(problem: 'A clock app is not on this device.');
      answerWithTimer();
      phone.noSound = true;
      await open(t);
      await say(t);
      expect(find.text('A clock app is not on this device.'), findsOneWidget);
    });

    void answerWithPhoneStep(String ask, String kind, String form) {
      api.heardQueue.add(ask);
      api.quickAnswers[ask] = QuickAnswer('It is done.', kind, form: form);
    }

    testWidgets('a cancelled alarm opens the clock app and ends the talk', (
      t,
    ) async {
      final ran = recordSteps();
      answerWithPhoneStep(
        'Cancel my next alarm',
        'clock',
        '{"device": "clock", "do": "cancel_alarm", "which": "next"}',
      );
      await open(t);
      await say(t);
      await t.pumpAndSettle();
      expect(ran, [const MusicStep('cancel_alarm', '', 'next')]);
      expect(find.byType(VoiceScreen), findsNothing);
    });

    void haveSamInContacts() {
      const sam = PhoneNumber(contactId: '1', name: 'Sam', number: '5550100');
      final realReadPhoneBook = readPhoneBook;
      readPhoneBook = () async => const PhoneBook([sam], canCall: true);
      addTearDown(() => readPhoneBook = realReadPhoneBook);
    }

    testWidgets('a call starts when Kevin has said who he calls', (t) async {
      final ran = recordSteps();
      haveSamInContacts();
      api.heardQueue.add('Call Sam');
      phone.hold = true;
      await open(t);
      await say(t);
      expect(phone.played, ['Calling Sam.']);
      expect(ran, isEmpty);
      await phone.stopPlaying(); // the end of the sound
      await t.pumpAndSettle();
      expect(ran, [const MusicStep('call', '5550100')]);
      expect(find.byType(VoiceScreen), findsNothing);
      // The contacts stay on the phone: no server was asked.
      expect(api.quickAsked, isEmpty);
      expect(api.sent, isEmpty);
    });

    testWidgets('stopping Kevin while he says it stops the call', (t) async {
      final ran = recordSteps();
      haveSamInContacts();
      api.heardQueue.add('Call Sam');
      phone.hold = true;
      await open(t);
      await say(t);
      await t.tap(find.byTooltip('Kevin'));
      await t.pump(const Duration(milliseconds: 50));
      expect(phone.played, ['Calling Sam.']);
      expect(ran, isEmpty);
    });

    testWidgets('a setting that did not change is never called done', (
      t,
    ) async {
      recordSteps(problem: 'This device has no flashlight.');
      answerWithPhoneStep(
        'Turn on the flashlight',
        'phone',
        '{"device": "phone", "do": "flashlight", "value": "on"}',
      );
      await open(t);
      await say(t);
      expect(phone.played, ['This device has no flashlight.']);
    });

    testWidgets('a card shows in the talk, and a tap ends the talk', (t) async {
      final opened = <String>[];
      openStore = (c) async {
        opened.add(c.id);
        return null;
      };
      addTearDown(() => openStore = (c) async => null);
      api.heardQueue.add('the Wikipedia app');
      api.nextTools = const ['apps'];
      api.nextApps = const [AppCard('play', 'org.wikipedia', 'Wikipedia')];
      await open(t);
      await say(t);
      expect(find.text('Wikipedia'), findsOneWidget);
      await t.tap(find.text('Open in Play Store'));
      await t.pumpAndSettle();
      expect(opened, ['org.wikipedia']);
      expect(find.byType(VoiceScreen), findsNothing);
    });

    testWidgets('the next thing you say goes to the same chat', (t) async {
      api.heardQueue.addAll(['What is for dinner?', 'And for lunch?']);
      await open(t);
      await say(t);
      await say(t);
      expect(api.sent, hasLength(2));
      final (words, chat, parent) = api.sent[1];
      expect(words, 'And for lunch?');
      expect(chat, 'new1');
      expect(parent, api.store['new1']![1].id);
      expect(find.text('Reply to: And for lunch?'), findsOneWidget);
    });

    testWidgets('a noise that is not words is not sent to Kevin', (t) async {
      api.heardQueue.add(' . ');
      await open(t);
      await say(t);
      expect(api.sent, isEmpty);
      expect(phone.played, isEmpty);
      expect(phone.listens, 2);
    });

    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
    }

    /// Kevin answers a first question, and is in the middle of his answer.
    Future<void> openWhileKevinTalks(WidgetTester t) async {
      api.heardQueue.add('Tell me a story');
      phone.hold = true;
      await open(t);
      await say(t);
      phone.echo();
      await settle(t);
      expect(phone.played, ['Reply to: Tell me a story']);
      expect(phone.cuts, 0);
    }

    /// Words, or a noise, over Kevin. He must be silent before they end.
    Future<void> talkOverKevin(WidgetTester t) async {
      phone.startTalking();
      await settle(t);
      expect(phone.cuts, 1);
      expect(find.text('I hear you...'), findsOneWidget);
      phone.stopTalking();
      await settle(t);
    }

    testWidgets('talking over Kevin stops him, and he answers the new words', (
      t,
    ) async {
      await openWhileKevinTalks(t);
      api.heardQueue.add('And the weather?');
      await talkOverKevin(t);
      expect(api.spokenSent, ['Tell me a story', 'And the weather?']);
      expect(phone.played.last, 'Reply to: And the weather?');
      expect(phone.played, hasLength(2));
      // The new answer can be interrupted too.
      expect(phone.listensOverKevin, 2);
    });

    testWidgets('a slow voice server does not make Kevin stop himself', (
      t,
    ) async {
      api.heardQueue.add('Tell me a story');
      api.sayWaits = Completer<void>();
      phone.hold = true;
      await open(t);
      await say(t);
      phone.quietRoom(); // his first sentence is not sound yet
      await settle(t);
      api.sayWaits!.complete();
      await settle(t);
      expect(phone.played, hasLength(1));
      phone.echo();
      await settle(t);
      expect(phone.cuts, 0);
    });

    testWidgets('"stop" over Kevin makes him quiet, and the talk goes on', (
      t,
    ) async {
      await openWhileKevinTalks(t);
      api.heardQueue.add('Stop.');
      await talkOverKevin(t);
      expect(api.spokenSent, ['Tell me a story']);
      expect(phone.played, hasLength(1));
      expect(phone.listens, 2);
      expect(find.text('I listen. Talk to me.'), findsOneWidget);
    });

    testWidgets('after a noise Kevin says his sentence again', (t) async {
      await openWhileKevinTalks(t);
      await talkOverKevin(t); // the server finds no words in it
      expect(api.spokenSent, ['Tell me a story']);
      expect(phone.played, [
        'Reply to: Tell me a story',
        'Reply to: Tell me a story',
      ]);
      expect(find.text('Kevin talks. Tap him to stop him.'), findsOneWidget);
      phone.hold = false;
      await phone.stopPlaying(); // the end of the sound
      await settle(t);
      expect(phone.listens, 2);
    });

    testWidgets('a phone that hears Kevin himself stops listening over him', (
      t,
    ) async {
      await openWhileKevinTalks(t);
      api.heardQueue.add('tell me a');
      await talkOverKevin(t);
      expect(phone.played, hasLength(2));
      await phone.stopPlaying();
      await settle(t);
      // The next answer: only a tap stops him.
      api.heardQueue.add('What is for dinner?');
      await say(t);
      await settle(t);
      expect(phone.played.last, 'Reply to: What is for dinner?');
      expect(phone.listensOverKevin, 1);
    });

    testWidgets('a server that does not answer ends the interrupted answer', (
      t,
    ) async {
      await openWhileKevinTalks(t);
      api.holdHeard = Completer<void>();
      phone.startTalking();
      phone.stopTalking();
      await settle(t);
      api.holdHeard!.completeError(StateError('no server'));
      await settle(t);
      expect(find.textContaining('could not reach the server'), findsOneWidget);
      expect(phone.played, hasLength(1));
      expect(phone.listens, 2);
    });

    testWidgets('a tap also stops Kevin', (t) async {
      api.heardQueue.add('Tell me a story');
      phone.hold = true;
      await open(t);
      await say(t);
      expect(
        find.text('Kevin talks. Talk or tap him to stop him.'),
        findsOneWidget,
      );
      expect(kevin(t).move, KevinMove.talk);
      expect(phone.listens, 1);
      // A tap on Kevin stops him, and the phone listens again.
      await t.tap(find.byTooltip('Kevin'));
      await t.pump(const Duration(milliseconds: 20));
      expect(phone.cuts, greaterThan(0));
      expect(phone.listens, 2);
      expect(find.text('I listen. Talk to me.'), findsOneWidget);
    });

    testWidgets('a phone that cannot play the sound says so, and goes on', (
      t,
    ) async {
      api.heardQueue.add('What is for dinner?');
      phone.noSound = true;
      await open(t);
      await say(t);
      // The answer can still be read, and the reason is the sound.
      expect(find.text('Reply to: What is for dinner?'), findsOneWidget);
      expect(find.textContaining('could not play the sound'), findsOneWidget);
      expect(find.textContaining('could not reach the server'), findsNothing);
      expect(phone.listens, 2);
    });

    testWidgets('while Kevin talks, the screen says where the volume is', (
      t,
    ) async {
      api.heardQueue.add('Tell me a story');
      phone.hold = true;
      await open(t);
      await say(t);
      expect(find.textContaining('media volume'), findsOneWidget);
    });

    testWidgets('"goodbye" ends the talk', (t) async {
      api.heardQueue.add('Goodbye Kevin.');
      await open(t);
      await say(t);
      await t.pumpAndSettle();
      expect(phone.played, ['Okay. Bye!']);
      expect(api.sent, isEmpty);
      expect(find.byType(VoiceScreen), findsNothing);
      expect(phone.disposed, isTrue);
    });

    testWidgets('with no microphone the screen says what to do', (t) async {
      phone.mic = false;
      await open(t);
      expect(find.text('I cannot use the microphone.'), findsOneWidget);
      expect(phone.listens, 0);
    });

    testWidgets('a server that does not answer does not end the talk', (
      t,
    ) async {
      api.heardQueue.add('What is for dinner?');
      api.brokenReads = 1;
      await open(t);
      await say(t);
      expect(find.textContaining('could not reach the server'), findsOneWidget);
      expect(phone.listens, 2);
    });

    testWidgets('an expired login sends the person back to sign in', (t) async {
      api.heardQueue.add('What is for dinner?');
      api.expiredOnSend = true;
      await open(t);
      await say(t);
      expect(signedOut, 1);
    });

    testWidgets('leaving the screen stops the microphone and the voice', (
      t,
    ) async {
      await open(t);
      await t.tap(find.text('Stop the talk'));
      await t.pumpAndSettle();
      expect(find.byType(VoiceScreen), findsNothing);
      expect(phone.disposed, isTrue);
      expect(phone.cuts, greaterThan(0));
    });

    testWidgets('in a chat the button is a microphone, and "send" as soon '
        'as you tap the box', (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: ChatScreen(
            api: api,
            conversation: api.chats.first,
            onSignedOut: () {},
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byTooltip('Talk with Kevin'), findsOneWidget);
      expect(find.byTooltip('Send'), findsNothing);
      // A tap on the box, before any letter: the button is "send".
      await t.tap(find.byType(TextField));
      await t.pump();
      expect(find.byTooltip('Send'), findsOneWidget);
      expect(find.byTooltip('Talk with Kevin'), findsNothing);
      // "Send" with an empty box sends nothing.
      await t.tap(find.byTooltip('Send'));
      await t.pump();
      expect(api.sent, isEmpty);
      // Out of the box again, with no words in it: the microphone is back.
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump();
      expect(find.byTooltip('Talk with Kevin'), findsOneWidget);
      // Words in the box keep it "send", in the box or not.
      await t.enterText(find.byType(TextField), 'Hello');
      await t.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump();
      expect(find.byTooltip('Send'), findsOneWidget);
      await t.tap(find.byTooltip('Send'));
      await t.pump(const Duration(seconds: 3)); // the wait for the reply
      await t.pumpAndSettle();
      expect(api.sent.single.$1, 'Hello');
      expect(find.byTooltip('Talk with Kevin'), findsOneWidget);
    });

    testWidgets('a talk from a chat goes on in that chat', (t) async {
      api.heardQueue.add('And for dessert?');
      await t.pumpWidget(
        MaterialApp(
          home: ChatScreen(
            api: api,
            conversation: api.chats.first,
            onSignedOut: () {},
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Talk with Kevin'));
      await t.pumpAndSettle();
      await say(t);
      final (words, chat, parent) = api.sent.single;
      expect((words, chat, parent), ('And for dessert?', 'c1', 'm2'));
      // Back in the chat, the spoken words are there to read.
      await t.tap(find.text('Stop the talk'));
      await t.pumpAndSettle();
      expect(find.text('And for dessert?'), findsOneWidget);
      expect(find.text('Reply to: And for dessert?'), findsOneWidget);
    });

    testWidgets('a quick ask in a talk from a chat is saved in that chat', (
      t,
    ) async {
      api.heardQueue.addAll(['weather', 'And for dessert?']);
      api.quickAnswers['weather'] = const QuickAnswer(
        'It is 54°F and sunny.',
        'weather',
      );
      await t.pumpWidget(
        MaterialApp(
          home: ChatScreen(
            api: api,
            conversation: api.chats.first,
            onSignedOut: () {},
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Talk with Kevin'));
      await t.pumpAndSettle();
      await say(t);
      expect(api.quickSaved.single, (
        'c1',
        'm2',
        'weather',
        'It is 54°F and sunny.',
      ));
      expect(phone.played, ['It is 54°F and sunny.']);
      // The next spoken ask goes under the saved answer.
      await say(t);
      expect(api.sent.single, ('And for dessert?', 'c1', 'qr1'));
    });

    testWidgets('the home screen has one button, and it is to talk', (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: HomeScreen(api: api, onSignedOut: () {}),
        ),
      );
      await t.pumpAndSettle();
      // A tap on the words opens the chat, ready to type: the button
      // there is "send" at once.
      await t.tap(find.text('Ask Kevin anything'));
      await t.pumpAndSettle();
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.byTooltip('Send'), findsOneWidget);
      expect(find.byTooltip('Talk with Kevin'), findsNothing);
    });

    testWidgets('the home screen has a button to talk', (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: HomeScreen(api: api, onSignedOut: () {}),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Talk with Kevin'));
      await t.pumpAndSettle();
      expect(find.text('I listen. Talk to me.'), findsOneWidget);
    });
  });

  group('the assistant panel', () {
    late FakeApi api;
    late FakeVoice phone;
    var closed = 0, asked = 0;
    var locked = false;

    setUp(() {
      KevinAvatar.live = false;
      api = FakeApi();
      phone = FakeVoice();
      closed = 0;
      asked = 0;
      locked = false;
      VoiceScreen.device = () => phone;
      VoiceScreen.askEvery = const Duration(milliseconds: 10);
      VoiceScreen.quiet = const Duration(hours: 1);
      phoneLocked = () async => locked;
      askUnlock = () async => asked++;
    });
    tearDown(() {
      VoiceScreen.device = PhoneVoice.new;
      VoiceScreen.askEvery = const Duration(milliseconds: 700);
      VoiceScreen.quiet = const Duration(seconds: 12);
    });

    Future<void> open(
      WidgetTester t, {
      bool signedIn = true,
      bool panel = true,
    }) async {
      t.view.physicalSize = const Size(400, 860);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: KevinApp.theme(Brightness.light),
          home: VoiceScreen(
            api: signedIn ? api : null,
            panel: panel,
            onSignedOut: () {},
            onClose: () => closed++,
          ),
        ),
      );
      await t.pump(const Duration(seconds: 1));
    }

    Future<void> say(WidgetTester t) async {
      phone.speak();
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
    }

    testWidgets('with the microphone off it waits for typing and never asks '
        'for the microphone', (t) async {
      phoneParts.value = const PhoneParts(mic: false, camera: true);
      addTearDown(() => phoneParts.value = PhoneParts.all);
      await open(t);
      expect(phone.asks, 0);
      expect(phone.listens, 0);
      expect(find.text('Type your question.'), findsOneWidget);
      expect(find.byTooltip('Talk to Kevin'), findsNothing);
    });

    testWidgets('with the microphone off a failed answer asks for typing', (
      t,
    ) async {
      phoneParts.value = const PhoneParts(mic: false, camera: true);
      addTearDown(() => phoneParts.value = PhoneParts.all);
      api.brokenReads = 1;
      await open(t);
      await t.tap(find.byType(TextField));
      await t.pump();
      await t.enterText(find.byType(TextField), 'What time is it?');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Tap the microphone to ask again.'), findsNothing);
      expect(find.text('Type to ask again.'), findsOneWidget);
      expect(phone.asks, 0);
    });

    testWidgets('it is a sheet at the bottom, and it listens at once', (
      t,
    ) async {
      api.heardQueue.add('Turn on the lights');
      api.nextTools = const ['home'];
      await open(t);
      expect(t.takeException(), isNull);
      // Not the full screen of a talk.
      expect(find.text('Talk with Kevin'), findsNothing);
      expect(find.text('I listen. Talk to me.'), findsOneWidget);
      // The sheet is in the lower part; the open app shows above it.
      expect(t.getRect(find.byType(TextField)).top, greaterThan(430));
      await say(t);
      expect(api.spokenSent, ['Turn on the lights']);
      expect(phone.played, ['Reply to: Turn on the lights']);
      expect(asked, 0);
    });

    testWidgets('in the panel, a failed reply says so', (t) async {
      api.heardQueue.add('Draw a cat');
      api.failReplies = true;
      await open(t);
      await say(t);
      expect(find.text('Kevin could not answer.'), findsOneWidget);
      expect(phone.played, isEmpty);
    });

    Future<void> type(WidgetTester t, String words) async {
      await t.tap(find.byType(TextField));
      await t.pump();
      await t.enterText(find.byType(TextField), words);
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
    }

    testWidgets('a typed question gets a spoken answer at first', (t) async {
      fakePhoneStorage(t);
      await open(t);
      await type(t, 'What time is it?');
      expect(phone.played, ['Reply to: What time is it?']);
    });

    testWidgets('with "Only speak when I talk", a typed question gets a silent '
        'answer and a spoken one a spoken answer', (t) async {
      fakePhoneStorage(t)['quiet-when-typed'] = '1';
      await open(t);
      await type(t, 'What time is it?');
      expect(find.text('Reply to: What time is it?'), findsOneWidget);
      expect(api.saidOutLoud, isEmpty);
      expect(phone.played, isEmpty);
      // Asked for in full, not in the short form for speaking.
      expect(api.sent.single.$1, 'What time is it?');
      expect(api.spokenSent, isEmpty);

      api.heardQueue.add('And the date?');
      await t.tap(find.byTooltip('Talk to Kevin'));
      await t.pump();
      await say(t);
      expect(phone.played, ['Reply to: And the date?']);
      expect(api.spokenSent, ['And the date?']);
    });

    testWidgets('a long silent answer scrolls, shows its formatting, '
        'and fits above the keyboard', (t) async {
      fakePhoneStorage(t)['quiet-when-typed'] = '1';
      final steps = [for (var i = 1; i <= 40; i++) '- Step $i'];
      api.quickAnswers['How do I bake bread?'] = QuickAnswer(
        '**Bread**\n\n${steps.join('\n')}',
        'recipe',
      );
      await open(t);
      await type(t, 'How do I bake bread?');
      expect(t.takeException(), isNull);
      expect(find.text('Bread'), findsOneWidget);
      final box = find.byType(TextField);
      expect(t.getRect(box).bottom, lessThan(860));
      expect(t.getRect(find.text('Step 40')).top, greaterThan(860));

      await t.scrollUntilVisible(
        find.text('Step 40'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        t.getRect(find.text('Step 40')).bottom,
        lessThan(t.getRect(box).top),
      );

      t.view.viewInsets = const FakeViewPadding(bottom: 400);
      addTearDown(t.view.resetViewInsets);
      await t.pump();
      expect(t.takeException(), isNull);
      expect(t.getRect(box).bottom, lessThan(860 - 400 + 1));
    });

    testWidgets('with "Only speak when I talk", a typed goodbye closes the '
        'panel without a word', (t) async {
      fakePhoneStorage(t)['quiet-when-typed'] = '1';
      await open(t);
      await type(t, 'Bye');
      expect(closed, 1);
      expect(phone.played, isEmpty);
    });

    testWidgets('typed words work too', (t) async {
      await open(t);
      await t.tap(find.byType(TextField));
      await t.pump();
      await t.enterText(find.byType(TextField), 'What time is it?');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(api.sent.single.$1, 'What time is it?');
      expect(find.text('Reply to: What time is it?'), findsOneWidget);
    });

    testWidgets('a phone that locks while Kevin works keeps an answer that '
        'used a tool until the unlock', (t) async {
      // Open when the ask is sent, locked when the answer comes.
      var checks = 0;
      phoneLocked = () async => checks++ > 0 && locked;
      locked = true;
      api.heardQueue.add('What is on my list?');
      api.nextTools = const ['memory'];
      await open(t);
      await say(t);
      expect(asked, 1);
      expect(
        find.text('Unlock your phone, and I will tell you.'),
        findsOneWidget,
      );
      expect(find.text('Reply to: What is on my list?'), findsNothing);
      expect(phone.played, isEmpty);
      locked = false;
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('Reply to: What is on my list?'), findsOneWidget);
      expect(phone.played, ['Reply to: What is on my list?']);
    });

    testWidgets('on a locked phone plain chat is answered, with no tools and '
        'in a chat of its own', (t) async {
      locked = true;
      api.heardQueue.add('Tell me a joke');
      await open(t);
      await say(t);
      expect(asked, 0);
      expect(api.lockedSent.single, startsWith('Tell me a joke'));
      expect(api.sent, isEmpty);
      expect(api.quickAsked, isEmpty);
      expect(phone.played.single, startsWith('Reply to: Tell me a joke'));
    });

    testWidgets('the full voice talk also sends a locked phone only safe '
        'asks', (t) async {
      locked = true;
      api.heardQueue.add('Tell me a joke');
      await open(t, panel: false);
      await say(t);
      expect(api.lockedSent.single, startsWith('Tell me a joke'));
      expect(api.sent, isEmpty);
      expect(api.quickAsked, isEmpty);
    });

    testWidgets('on a locked phone the weather is answered', (t) async {
      locked = true;
      api.heardQueue.add('weather');
      api.lockedAnswers['weather'] = const QuickAnswer(
        'It is sunny.',
        'weather',
      );
      await open(t);
      await say(t);
      expect(asked, 0);
      expect(phone.played, ['It is sunny.']);
      expect(api.lockedSent, isEmpty);
      expect(api.sent, isEmpty);
    });

    testWidgets('on a locked phone the lights work without the unlock', (
      t,
    ) async {
      locked = true;
      api.heardQueue.add('Lights on');
      api.lockedAnswers['Lights on'] = const QuickAnswer(
        'Turned on the lights',
        'home',
      );
      await open(t);
      await say(t);
      expect(asked, 0);
      expect(phone.played, ['Turned on the lights']);
      expect(api.quickAsked, isEmpty);
      expect(api.lockedSent, isEmpty);
    });

    testWidgets('on a locked phone a timer starts without the unlock', (
      t,
    ) async {
      final ran = <MusicStep>[];
      final realRun = runMusic;
      runMusic = (step) async {
        ran.add(step);
        return null;
      };
      addTearDown(() => runMusic = realRun);
      locked = true;
      api.heardQueue.add('Set a timer for 5 minutes');
      api.lockedAnswers['Set a timer for 5 minutes'] = const QuickAnswer(
        'Your 5 minute timer is set.',
        'clock',
        form: '{"device": "clock", "do": "timer", "seconds": 300, "label": ""}',
      );
      await open(t);
      await say(t);
      expect(asked, 0);
      expect(phone.played, ['Your 5 minute timer is set.']);
      expect(ran.single.action, 'timer');
      expect(ran.single.mode, '300');
    });

    testWidgets('on a locked phone the front door waits for the unlock, and '
        'the open door of the server hears nothing before it', (t) async {
      locked = true;
      api.heardQueue.add('Unlock the door');
      api.lockedReply = 'Unlock.';
      api.nextTools = const ['home'];
      await open(t);
      await say(t);
      expect(asked, 1);
      expect(
        find.text('Unlock your phone, and I will do that.'),
        findsOneWidget,
      );
      expect(api.quickAsked, isEmpty);
      expect(api.sent, isEmpty);
      expect(phone.played, isEmpty);
      locked = false;
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(milliseconds: 50));
      expect(api.quickAsked, ['Unlock the door']);
      expect(phone.played, ['Reply to: Unlock the door']);
    });

    testWidgets('on a locked phone a call waits for the unlock', (t) async {
      var reads = 0;
      final realReadPhoneBook = readPhoneBook;
      readPhoneBook = () async {
        reads++;
        return const PhoneBook([]);
      };
      addTearDown(() => readPhoneBook = realReadPhoneBook);
      locked = true;
      api.heardQueue.add('Call Sam');
      await open(t);
      await say(t);
      expect(asked, 1);
      expect(reads, 0);
      expect(api.lockedSent, isEmpty);
      locked = false;
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(milliseconds: 50));
      expect(reads, 1);
    });

    testWidgets('a server with no entry for a locked phone: every ask waits '
        'for the unlock', (t) async {
      locked = true;
      api.hasLockedChat = false;
      api.heardQueue.add('Tell me a joke');
      await open(t);
      await say(t);
      expect(asked, 1);
      expect(api.sent, isEmpty);
      expect(phone.played, isEmpty);
      locked = false;
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(milliseconds: 50));
      expect(api.sent.single.$1, startsWith('Tell me a joke'));
    });

    testWidgets('an app card shows in the panel, and a tap opens the store', (
      t,
    ) async {
      final opened = <String>[];
      openStore = (c) async {
        opened.add(c.id);
        return null;
      };
      addTearDown(() => openStore = (c) async => null);
      api.heardQueue.add('Wikipedia android app');
      api.nextTools = const ['apps'];
      api.nextApps = const [
        AppCard(
          'play',
          'org.wikipedia',
          'Wikipedia',
          by: 'Wikimedia Foundation',
        ),
      ];
      await open(t);
      await say(t);
      expect(t.takeException(), isNull);
      expect(find.text('Wikipedia'), findsOneWidget);
      expect(find.text('Open in Play Store'), findsOneWidget);
      await t.tap(find.text('Open in Play Store'));
      await t.pump();
      expect(opened, ['org.wikipedia']);
      expect(closed, 1);
    });

    testWidgets('a quick weather answer shows its card in the panel', (
      t,
    ) async {
      api.quickAnswers['weather today'] = QuickAnswer(
        "It is 18°F and sunny in Ankeny, IA. Today's high is 18° and the low "
            'is 13°.',
        'weather',
        form: jsonEncode(hourForm()),
      );
      api.heardQueue.add('weather today');
      await open(t);
      await say(t);
      expect(t.takeException(), isNull);
      expect(find.text('Thursday • Ankeny, IA'), findsOneWidget);
      expect(find.text('12 PM').hitTestable(), findsOneWidget);
      expect(api.sent, isEmpty);
    });

    testWidgets('three cards and the keyboard still fit in the panel', (
      t,
    ) async {
      api.nextTools = const ['apps'];
      api.nextApps = const [
        AppCard(
          'fdroid',
          'a.b.own',
          'Own App',
          summary:
              'A long '
              'summary that takes two or three lines on a small phone screen.',
        ),
        AppCard('play', 'a.b', 'Play App', by: 'Maker', summary: 'More words.'),
        AppCard(
          'play',
          'c.d',
          'Other App',
          by: 'Maker',
          summary: 'More words.',
        ),
      ];
      await open(t);
      await t.tap(find.byType(TextField));
      await t.pump();
      await t.enterText(find.byType(TextField), 'Some app');
      await t.tap(find.byTooltip('Send'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(t.view.resetViewInsets);
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.text('Own App'), findsOneWidget);
      expect(t.getRect(find.byType(TextField)).bottom, lessThan(860 - 300 + 1));
    });

    testWidgets('the next question clears the cards', (t) async {
      api.heardQueue.addAll(['the Wikipedia app', 'Thanks']);
      api.nextTools = const ['apps'];
      api.nextApps = const [AppCard('play', 'org.wikipedia', 'Wikipedia')];
      await open(t);
      await say(t);
      expect(find.text('Wikipedia'), findsOneWidget);
      api.nextApps = const [];
      // The panel's microphone is off after one answer: the button asks again.
      await t.tap(find.byTooltip('Talk to Kevin'));
      await t.pump(const Duration(milliseconds: 50));
      await say(t);
      expect(find.text('Reply to: Thanks'), findsOneWidget);
      expect(find.text('Wikipedia'), findsNothing);
    });

    testWidgets('on a locked phone a card waits for the unlock', (t) async {
      locked = true;
      api.heardQueue.add('the Wikipedia app');
      api.lockedReply = 'UNLOCK';
      api.nextTools = const ['apps'];
      api.nextApps = const [AppCard('play', 'org.wikipedia', 'Wikipedia')];
      await open(t);
      await say(t);
      expect(asked, 1);
      expect(find.text('Wikipedia'), findsNothing);
      locked = false;
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('Wikipedia'), findsOneWidget);
    });

    testWidgets('after one answer the microphone is off, and the button '
        'turns it on again', (t) async {
      api.heardQueue.addAll(['What time is it?', 'And the date?']);
      await open(t);
      await say(t);
      await t.pump(const Duration(seconds: 1));
      expect(phone.played, ['Reply to: What time is it?']);
      expect(phone.listens, 1);
      expect(
        find.text('Tap the microphone to ask again.'),
        findsNothing,
        reason: 'the answer stays on the screen',
      );
      expect(find.byTooltip('Talk to Kevin'), findsOneWidget);
      await t.tap(find.byTooltip('Talk to Kevin'));
      await t.pump(const Duration(milliseconds: 50));
      expect(phone.listens, 2);
      expect(find.text('I listen. Talk to me.'), findsOneWidget);
      await say(t);
      expect(api.spokenSent, ['What time is it?', 'And the date?']);
    });

    testWidgets('talking over Kevin works in the panel, and the microphone '
        'is off after the answer', (t) async {
      phone.hold = true;
      api.heardQueue.addAll(['What time is it?', 'And the date?']);
      await open(t);
      await say(t);
      phone.echo();
      phone.startTalking();
      phone.stopTalking();
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(api.spokenSent, ['What time is it?', 'And the date?']);
      expect(phone.played.last, 'Reply to: And the date?');
      final stopsBefore = phone.stops;
      await phone.stopPlaying(); // the end of the sound
      await t.pump(const Duration(milliseconds: 50));
      expect(phone.stops, greaterThan(stopsBefore));
      expect(phone.listens, 1);
      expect(find.byTooltip('Talk to Kevin'), findsOneWidget);
    });

    testWidgets('a typed question also leaves the microphone off', (t) async {
      await open(t);
      await t.tap(find.byType(TextField));
      await t.pump();
      await t.enterText(find.byType(TextField), 'What time is it?');
      await t.tap(find.byTooltip('Send'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Reply to: What time is it?'), findsOneWidget);
      expect(phone.listens, 1);
      expect(phone.listensOverKevin, 0);
      expect(find.byTooltip('Talk to Kevin'), findsOneWidget);
    });

    testWidgets('a tap on Kevin stops him, and the microphone stays off', (
      t,
    ) async {
      phone.hold = true;
      api.heardQueue.add('Tell me a long story');
      await open(t);
      await say(t);
      expect(phone.played, ['Reply to: Tell me a long story']);
      // Kevin sits above the sheet's top edge, outside the area that takes
      // taps, so the handler is called directly here.
      t
          .widget<GestureDetector>(
            find
                .ancestor(
                  of: find.byType(KevinAvatar),
                  matching: find.byType(GestureDetector),
                )
                .first,
          )
          .onTap!();
      await t.pump(const Duration(milliseconds: 50));
      expect(phone.cuts, greaterThan(0));
      expect(phone.listens, 1);
      expect(find.byTooltip('Talk to Kevin'), findsOneWidget);
    });

    testWidgets('a server error says so once, and the microphone stays off', (
      t,
    ) async {
      api.heardQueue.add('What is for dinner?');
      api.brokenReads = 1;
      await open(t);
      await say(t);
      await t.pump(const Duration(seconds: 1));
      expect(find.text('I could not reach the server.'), findsOneWidget);
      expect(find.text('Tap the microphone to ask again.'), findsOneWidget);
      expect(phone.listens, 1);
    });

    testWidgets('a typed question is not lost to a spoken turn given up', (
      t,
    ) async {
      api.heardQueue.add('What do I need tomorrow?');
      api.holdHeard = Completer<void>();
      await open(t);
      await say(t); // the sentence is with the server, the answer waits
      expect(api.spokenSent, isEmpty);
      await t.tap(find.byType(TextField));
      await t.pump();
      await t.enterText(find.byType(TextField), 'And Friday?');
      // The typed question waits while the microphone turns off, and just
      // then the old spoken sentence comes back.
      phone.stopGate = Completer<void>();
      await t.tap(find.byTooltip('Send'));
      await t.pump();
      api.holdHeard!.complete();
      await t.pump();
      phone.stopGate!.complete();
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(api.spokenSent, hasLength(1));
      expect(api.spokenSent.single, startsWith('And Friday?'));
    });

    testWidgets('nobody signed in: it says so, and does not listen', (t) async {
      await open(t, signedIn: false);
      expect(
        find.text('Open the Kevin app and sign in first.'),
        findsOneWidget,
      );
      expect(phone.listens, 0);
    });

    testWidgets('a silent room closes it', (t) async {
      VoiceScreen.quiet = const Duration(milliseconds: 300);
      await open(t);
      expect(closed, 1);
    });

    testWidgets('a tap outside closes it', (t) async {
      await open(t);
      await t.tapAt(const Offset(200, 60));
      expect(closed, 1);
    });
  });

  group('the live camera', () {
    late FakeApi api;
    late FakeVoice phone;
    late FakeEye eye;

    setUp(() {
      KevinAvatar.live = false;
      api = FakeApi();
      phone = FakeVoice();
      eye = FakeEye();
      VoiceScreen.device = () => phone;
      VoiceScreen.eye = () => eye;
      VoiceScreen.askEvery = const Duration(milliseconds: 10);
    });
    tearDown(() {
      VoiceScreen.device = PhoneVoice.new;
      VoiceScreen.eye = PhoneEye.new;
      VoiceScreen.askEvery = const Duration(milliseconds: 700);
    });

    Future<void> open(WidgetTester t, {bool panel = false}) async {
      t.view.physicalSize = const Size(800, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: KevinApp.theme(Brightness.light),
          home: VoiceScreen(
            api: api,
            panel: panel,
            onSignedOut: () {},
            onClose: () {},
          ),
        ),
      );
      await t.pump(const Duration(seconds: 1));
    }

    Future<void> say(WidgetTester t) async {
      phone.speak();
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
    }

    Photo frame(int n) => Photo(Uint8List.fromList([n]), 768, 432);

    testWidgets('with the camera off in Settings there is no camera button', (
      t,
    ) async {
      phoneParts.value = const PhoneParts(mic: true, camera: false);
      addTearDown(() => phoneParts.value = PhoneParts.all);
      await open(t);
      expect(find.text('Show Kevin'), findsNothing);
      expect(find.text('Stop the talk'), findsOneWidget);
    });

    testWidgets('with the camera off, the words go alone', (t) async {
      api.heardQueue.add('What is for dinner?');
      await open(t);
      expect(find.text('Show Kevin'), findsOneWidget);
      expect(find.byKey(const Key('eye')), findsNothing);
      await say(t);
      expect(api.spokenSent, ['What is for dinner?']);
      expect(api.sentFiles, [null]);
      expect(api.photos, isEmpty);
    });

    testWidgets('with the camera on, each sentence goes with a new frame', (
      t,
    ) async {
      api.heardQueue.addAll(['What is this?', 'And this?']);
      eye.frames.addAll([frame(1), frame(2)]);
      await open(t);
      await t.tap(find.text('Show Kevin'));
      await t.pump();
      expect(eye.on, isTrue);
      expect(find.byKey(const Key('eye')), findsOneWidget);
      expect(find.text('Camera off'), findsOneWidget);
      expect(find.text('Show me, and talk to me.'), findsOneWidget);
      await say(t);
      await say(t);
      expect(api.spokenSent, ['What is this?', 'And this?']);
      expect([for (final p in api.photos) p.bytes.single], [1, 2]);
      expect(api.sentFiles, hasLength(2));
      expect(api.sentFiles.every((f) => f?.single['file_id'] == 'f1'), isTrue);
      expect(t.takeException(), isNull);
    });

    testWidgets('no frame: the words still go, and the screen says so', (
      t,
    ) async {
      api.heardQueue.add('What is this?');
      await open(t);
      await t.tap(find.text('Show Kevin'));
      await t.pump();
      await say(t);
      expect(api.spokenSent, ['What is this?']);
      expect(api.sentFiles, [null]);
      expect(find.text('I could not see this time.'), findsOneWidget);
      expect(phone.played, ['Reply to: What is this?']);
    });

    testWidgets('no frame and no sound: the screen says why it is quiet', (
      t,
    ) async {
      phone.noSound = true;
      api.heardQueue.add('What is this?');
      await open(t);
      await t.tap(find.text('Show Kevin'));
      await t.pump();
      await say(t);
      expect(
        find.text('I could not play the sound. My answer is on the screen.'),
        findsOneWidget,
      );
    });

    testWidgets('a camera that cannot start says why, and stays off', (
      t,
    ) async {
      eye.refuse = 'Allow the camera for Kevin in the settings of the phone.';
      await open(t);
      await t.tap(find.text('Show Kevin'));
      await t.pump();
      expect(find.text(eye.refuse!), findsOneWidget);
      expect(find.text('Show Kevin'), findsOneWidget);
      expect(find.byKey(const Key('eye')), findsNothing);
    });

    testWidgets('the camera turns off with its button, in the background, '
        'and when the talk ends', (t) async {
      await open(t);
      await t.tap(find.text('Show Kevin'));
      await t.pump();
      await t.tap(find.text('Camera off'));
      await t.pump();
      expect(eye.on, isFalse);
      expect(find.text('Show Kevin'), findsOneWidget);

      await t.tap(find.text('Show Kevin'));
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await t.pump();
      expect(eye.on, isFalse);
      // A hidden app draws nothing: look at the screen after it is back.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(find.text('Show Kevin'), findsOneWidget);

      await t.tap(find.text('Show Kevin'));
      await t.pump();
      expect(eye.on, isTrue);
      await t.pumpWidget(const SizedBox());
      expect(eye.on, isFalse);
    });

    testWidgets('the other-camera button flips the camera', (t) async {
      await open(t);
      await t.tap(find.text('Show Kevin'));
      await t.pump();
      await t.tap(find.byTooltip('Other camera'));
      await t.pump();
      expect(eye.flips, 1);
    });

    testWidgets('the other camera fails: the first one stays, and it says so', (
      t,
    ) async {
      eye.flipRefuse = 'I cannot use the other camera.';
      await open(t);
      await t.tap(find.text('Show Kevin'));
      await t.pump();
      await t.tap(find.byTooltip('Other camera'));
      await t.pump();
      expect(find.text('I cannot use the other camera.'), findsOneWidget);
      expect(find.text('Camera off'), findsOneWidget);
      expect(find.byKey(const Key('eye')), findsOneWidget);
    });

    testWidgets('no camera opens after a flip: the camera is off, and it says '
        'why', (t) async {
      eye.flipRefuse = 'I cannot use the camera.';
      eye.flipKills = true;
      await open(t);
      await t.tap(find.text('Show Kevin'));
      await t.pump();
      await t.tap(find.byTooltip('Other camera'));
      await t.pump();
      expect(find.text('I cannot use the camera.'), findsOneWidget);
      expect(find.text('Show Kevin'), findsOneWidget);
      expect(find.byKey(const Key('eye')), findsNothing);
      expect(find.text('I listen. Talk to me.'), findsOneWidget);
    });

    testWidgets('the assistant panel has no camera', (t) async {
      await open(t, panel: true);
      expect(find.text('Show Kevin'), findsNothing);
      expect(eye.starts, 0);
    });
  });

  group('the screen under the panel', () {
    late FakeApi api;
    late FakeVoice phone;
    Photo? screen;

    setUp(() {
      KevinAvatar.live = false;
      api = FakeApi();
      phone = FakeVoice();
      screen = Photo(Uint8List.fromList([7]), 922, 2048);
      VoiceScreen.device = () => phone;
      VoiceScreen.screen = () async => screen;
      VoiceScreen.askEvery = const Duration(milliseconds: 10);
      phoneLocked = () async => false;
    });
    tearDown(() {
      VoiceScreen.device = PhoneVoice.new;
      VoiceScreen.screen = takeScreen;
      VoiceScreen.askEvery = const Duration(milliseconds: 700);
    });

    Future<void> open(WidgetTester t, {bool panel = true}) async {
      t.view.physicalSize = const Size(400, 860);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: KevinApp.theme(Brightness.light),
          home: VoiceScreen(
            api: api,
            panel: panel,
            onSignedOut: () {},
            onClose: () {},
          ),
        ),
      );
      await t.pump(const Duration(seconds: 1));
    }

    Future<void> say(WidgetTester t) async {
      phone.speak();
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
    }

    testWidgets('stays on the phone when nobody asks about it', (t) async {
      api.heardQueue.add('What is for dinner?');
      await open(t);
      expect(find.text('Ask about screen'), findsOneWidget);
      await say(t);
      expect(api.spokenSent, ['What is for dinner?']);
      expect(api.photos, isEmpty);
    });

    testWidgets('goes along when the words ask about it', (t) async {
      api.heardQueue.add("What's on my screen?");
      await open(t);
      await say(t);
      expect([for (final p in api.photos) p.bytes.single], [7]);
      expect(api.sentFiles.single?.single['file_id'], 'f1');
    });

    testWidgets('goes with one question after a tap on its button', (t) async {
      api.heardQueue.addAll(['How much is it?', 'Thank you very much']);
      await open(t);
      await t.tap(find.text('Ask about screen'));
      await t.pump();
      expect(find.text('Screen added'), findsOneWidget);
      // The tap does not stop the listening.
      expect(find.text('I listen. Talk to me.'), findsOneWidget);
      await say(t);
      expect(api.photos, hasLength(1));
      expect(find.text('Ask about screen'), findsOneWidget);
      await t.tap(find.byTooltip('Talk to Kevin'));
      await t.pump();
      await say(t);
      expect(api.spokenSent, hasLength(2));
      expect(api.photos, hasLength(1));
    });

    testWidgets('a second tap takes it off again', (t) async {
      api.heardQueue.add('What is for dinner?');
      await open(t);
      await t.tap(find.text('Ask about screen'));
      await t.pump();
      await t.tap(find.text('Screen added'));
      await t.pump();
      await say(t);
      expect(api.photos, isEmpty);
    });

    testWidgets('goes with typed words too', (t) async {
      await open(t);
      await t.tap(find.byType(TextField));
      await t.pump();
      await t.enterText(find.byType(TextField), 'Summarize this page');
      await t.tap(find.byTooltip('Send'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(api.photos, hasLength(1));
    });

    testWidgets('without a picture there is no button, and Kevin says that he '
        'could not see', (t) async {
      screen = null;
      api.heardQueue.add("What's on my screen?");
      await open(t);
      expect(find.text('Ask about screen'), findsNothing);
      await say(t);
      expect(api.spokenSent, ["What's on my screen?"]);
      expect(api.photos, isEmpty);
      expect(find.text('I could not see this time.'), findsOneWidget);
    });

    testWidgets('the full talk does not take it', (t) async {
      api.heardQueue.add("What's on my screen?");
      await open(t, panel: false);
      expect(find.text('Ask about screen'), findsNothing);
      await say(t);
      expect(api.photos, isEmpty);
    });
  });

  test('only words about the screen send it', () {
    const about = [
      "What's on my screen?",
      'What’s on my screen',
      'What does it say on this screen?',
      'Can you see my screen?',
      'Explain this screen',
      'Summarize this article',
      'Is this website safe?',
    ];
    const notAbout = [
      'Make my screen brighter',
      'Put the weather on the screen',
      'Show the calendar on the screen in the kitchen',
      'How long is my screen time today?',
      'Turn off the living room screen',
      'What is for dinner?',
    ];
    for (final words in about) {
      expect(asksAboutScreen(words), isTrue, reason: words);
    }
    for (final words in notAbout) {
      expect(asksAboutScreen(words), isFalse, reason: words);
    }
  });
}
