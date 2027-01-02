// A spoken conversation with Kevin, hands-free.
//
//   1. The phone listens. The Ear finds where a sentence starts and ends.
//   2. The sentence goes to the home server, which turns it into words.
//   3. The words go to Kevin as a chat message. The app waits for his answer.
//   4. The home server turns the answer into sound, one sentence at a time,
//      and the phone plays it. Then the phone listens again.
//
// While Kevin answers a spoken question the phone listens too, so the person
// can talk over him: he stops, and answers the new words.
//
// With the camera on (live_eye.dart, full screen only), each sentence also
// goes with one frame: what the camera saw when the sentence ended.
//
// The panel can send the app under it instead (screen_look.dart).
//
// The sound never leaves the house: the hearing and the voice are both
// programs on the home server. The talk is also saved as a normal chat, so
// the words can be read later.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';

import 'act_at_once.dart';
import 'api.dart';
import 'app_card.dart';
import 'app_card_view.dart';
import 'call_ask.dart';
import 'home_chats.dart';
import 'kevin_avatar.dart';
import 'kevin_markdown.dart';
import 'live_eye.dart';
import 'music.dart';
import 'look.dart';
import 'photo.dart';
import 'proposal_card.dart';
import 'reminders.dart';
import 'screen_look.dart';
import 'settings.dart';
import 'store.dart';
import 'wake_word.dart';
import 'place_card.dart';
import 'place_card_view.dart';
import 'weather_card.dart';
import 'weather_card_view.dart';

/// What the phone can do for a talk. A test puts a fake one here.
abstract class VoiceDevice {
  /// True when the person lets the app use the microphone.
  Future<bool> allowed();

  /// The sound from the microphone: 16 kHz, 16 bit, one channel, in parts.
  /// [whileKevinTalks]: the phone takes Kevin's own voice out of it.
  Future<Stream<Uint8List>> listen({bool whileKevinTalks = false});
  Future<void> stopListening();

  /// Plays a .wav file. Ends when the sound ends, or when it is stopped.
  Future<void> play(Uint8List wav);
  Future<void> stopPlaying();
  void dispose();
}

class PhoneVoice implements VoiceDevice {
  final _mic = AudioRecorder();
  final _player = AudioPlayer();
  Completer<void>? _cut;
  bool _ready = false;

  /// Kevin's voice comes out of the loudspeaker, at the media volume, like
  /// music does. Set one time, before the first sound.
  Future<void> _prepare() async {
    if (_ready) return;
    _ready = true;
    await _player.setAudioContext(
      AudioContext(
        android: const AudioContextAndroid(
          audioMode: AndroidAudioMode.normal,
          usageType: AndroidUsageType.media,
          contentType: AndroidContentType.speech,
          audioFocus: AndroidAudioFocus.gain,
          stayAwake: true,
        ),
      ),
    );
    await _player.setVolume(1);
  }

  @override
  Future<bool> allowed() => _mic.hasPermission();

  @override
  Future<Stream<Uint8List>> listen({
    bool whileKevinTalks = false,
  }) => _mic.startStream(
    RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: Ear.rate,
      numChannels: 1,
      noiseSuppress: true,
      autoGain: true,
      echoCancel: whileKevinTalks,
      // The microphone does not take over the sound of the phone: no phone
      // call mode, and no switch to a Bluetooth headset. With those, Kevin's
      // voice went somewhere the person could not hear it.
      audioInterruption: AudioInterruptionMode.none,
      androidConfig: AndroidRecordConfig(
        manageBluetooth: false,
        // Many phones only remove the echo from this source.
        audioSource: whileKevinTalks
            ? AndroidAudioSource.voiceCommunication
            : AndroidAudioSource.defaultSource,
      ),
    ),
  );

  @override
  Future<void> stopListening() async {
    if (await _mic.isRecording()) await _mic.stop();
  }

  @override
  Future<void> play(Uint8List wav) async {
    final cut = _cut = Completer<void>();
    await _prepare();
    // A file plays on every phone. Sound straight from memory does not.
    final file = File('${Directory.systemTemp.path}/kevin-says.wav');
    await file.writeAsBytes(wav, flush: true);
    if (cut.isCompleted) return;
    final done = _player.onPlayerComplete.first;
    await _player.play(DeviceFileSource(file.path, mimeType: 'audio/wav'));
    await Future.any([done, cut.future]);
    // A stop that came while the player was starting did not reach it.
    if (cut.isCompleted) await _player.stop();
  }

  @override
  Future<void> stopPlaying() async {
    if (!(_cut?.isCompleted ?? true)) _cut!.complete();
    await _player.stop();
  }

  @override
  void dispose() {
    _mic.dispose();
    _player.dispose();
  }
}

/// Finds the sentences a person says in the sound from the microphone.
///
/// It learns how loud the room is when nobody talks. Sound that is clearly
/// louder than that, for a short time, is the start of a sentence. A full
/// second of quiet is its end.
class Ear {
  /// [endMs]: how long a quiet ends a sentence. Reading sentences for a voice
  /// (voices.dart) waits longer, so a pause in the middle does not cut it.
  Ear({this.endMs = 1000}) : _overKevin = false, _learnMs = 300, _startMs = 120;

  /// Hears a person who talks over Kevin. The microphone still gets some of
  /// Kevin's voice from the loudspeaker, so only sound that is clearly louder
  /// than that counts. [roomLoudness]: from the Ear that heard the question.
  Ear.whileKevinTalks({required double roomLoudness})
    : endMs = 1000,
      _overKevin = true,
      _learnMs = 1000,
      _startMs = 240,
      _room = roomLoudness;

  final int endMs;
  final bool _overKevin;
  final int _learnMs, _startMs;

  /// How long the last sentence had loud sound in it, in milliseconds.
  int lastTalkMs = 0;

  static const rate = 16000;
  static const _frame = rate ~/ 50 * 2; // 20 ms of sound, in bytes
  static const _leastMs = 300, _mostMs = 30000, _beforeMs = 300;

  double _room = 150; // how loud the room is with nobody talking
  double _echo = 0; // how loud Kevin's own voice is in the microphone
  final _left = BytesBuilder(); // sound that is not yet a full frame
  final _before = <Uint8List>[]; // the last moments before a sentence
  final _said = BytesBuilder();
  int _loudMs = 0, _quietMs = 0, _talkMs = 0, _allMs = 0, _heardMs = 0;

  /// True from the start of a sentence to its end.
  bool talking = false;

  double get roomLoudness => _room;

  /// How loud the sound is now, from 0 to 1. For the picture on the screen.
  double level = 0;

  /// Takes the next part of the sound. Gives back a whole sentence as a
  /// .wav file when one has just ended, else null.
  Uint8List? hear(Uint8List part) {
    _left.add(part);
    final all = _left.takeBytes();
    Uint8List? sentence;
    var at = 0;
    for (; at + _frame <= all.length; at += _frame) {
      sentence =
          _frameIn(Uint8List.sublistView(all, at, at + _frame)) ?? sentence;
    }
    _left.add(Uint8List.sublistView(all, at));
    return sentence;
  }

  Uint8List? _frameIn(Uint8List frame) {
    final samples = ByteData.sublistView(frame);
    var sum = 0.0;
    for (var i = 0; i < frame.length; i += 2) {
      final v = samples.getInt16(i, Endian.little);
      sum += v * v;
    }
    final loudness = math.sqrt(sum / (frame.length / 2));
    level = (loudness / 6000).clamp(0.0, 1.0);
    // The first moment is only to learn the room: a fan or a car that is
    // loud all the time is not a person who talks.
    if (_heardMs < _learnMs) {
      _heardMs += 20;
      if (_overKevin) {
        _echo = math.max(_echo, loudness);
      } else {
        _room = _heardMs == 20 ? loudness : _room * 0.7 + loudness * 0.3;
      }
      return null;
    }
    final loud = _isLoud(loudness);
    if (!talking) {
      if (!loud) _learnFrom(loudness);
      _before.add(frame);
      if (_before.length > _beforeMs ~/ 20) _before.removeAt(0);
      _loudMs = loud ? _loudMs + 20 : 0;
      if (_loudMs >= _startMs) {
        talking = true;
        _before.forEach(_said.add);
        _before.clear();
        _quietMs = 0;
        _talkMs = _loudMs;
        _allMs = _loudMs;
      }
      return null;
    }
    _said.add(frame);
    _allMs += 20;
    if (loud) {
      _quietMs = 0;
      _talkMs += 20;
    } else {
      _quietMs += 20;
    }
    if (_quietMs < endMs && _allMs < _mostMs) return null;
    talking = false;
    _loudMs = 0;
    final pcm = _said.takeBytes();
    lastTalkMs = _talkMs;
    // A cough or a door is short. That is not a sentence.
    return _talkMs >= _leastMs ? wavOf(pcm) : null;
  }

  bool _isLoud(double loudness) {
    final overRoom = loudness > math.max(_room * 3, 500);
    // Once the person talks Kevin is silent, so his echo is gone.
    if (!_overKevin || talking) return overRoom;
    return overRoom && loudness > _echo * 2;
  }

  /// Takes in how loud it is while no person talks.
  void _learnFrom(double loudness) {
    if (_overKevin) {
      // Falls slowly, so a short pause of Kevin does not make it forget.
      _echo = math.max(loudness, _echo * 0.995);
    } else {
      _room = _room * 0.95 + loudness * 0.05;
    }
  }
}

/// A .wav file around raw sound (16 kHz, 16 bit, one channel).
Uint8List wavOf(Uint8List pcm, {int rate = Ear.rate}) {
  final head = ByteData(44);
  void word(int at, String s) {
    for (var i = 0; i < 4; i++) {
      head.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  word(0, 'RIFF');
  head.setUint32(4, 36 + pcm.length, Endian.little);
  word(8, 'WAVE');
  word(12, 'fmt ');
  head.setUint32(16, 16, Endian.little);
  head.setUint16(20, 1, Endian.little); // plain sound, not packed
  head.setUint16(22, 1, Endian.little); // one channel
  head.setUint32(24, rate, Endian.little);
  head.setUint32(28, rate * 2, Endian.little);
  head.setUint16(32, 2, Endian.little);
  head.setUint16(34, 16, Endian.little);
  word(36, 'data');
  head.setUint32(40, pcm.length, Endian.little);
  return (BytesBuilder()
        ..add(head.buffer.asUint8List())
        ..add(pcm))
      .takeBytes();
}

/// An answer in parts that are said one after the other. The first part is
/// ready fast, so Kevin starts to talk before the whole answer is sound.
List<String> sentences(String text) {
  final out = <String>[];
  var now = '';
  for (final piece in text.trim().split(RegExp(r'(?<=[.!?…])\s+|\n+'))) {
    final p = piece.trim();
    if (p.isEmpty) continue;
    now = now.isEmpty ? p : '$now $p';
    // A very short part ("Sure.") goes with the next one.
    if (now.length >= 30) {
      out.add(now);
      now = '';
    }
  }
  if (now.isNotEmpty) out.add(now);
  return out;
}

/// [text] in small letters, with one space between words and no marks.
String _plainWords(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// True when words said over Kevin only ask him to be quiet. The talk goes
/// on, where "stop" to a Kevin who listens ends it ([saysGoodbye]).
bool saysBeQuiet(String heard) => const {
  'stop',
  'stop it',
  'stop kevin',
  'kevin stop',
  'okay stop',
  'ok stop',
  'stop talking',
  'be quiet',
  'quiet',
  'wait',
  'enough',
}.contains(_plainWords(heard));

/// True when the phone heard Kevin himself: the words in [heard] are in the
/// [sentence] he was saying, in the same order.
bool isKevinsOwnVoice(String heard, String sentence) =>
    ' ${_plainWords(sentence)} '.contains(' ${_plainWords(heard)} ');

/// True when the person ends the talk with their words.
bool saysGoodbye(String heard) {
  return const {
    'stop',
    'goodbye',
    'bye',
    'bye bye',
    'bye kevin',
    'goodbye kevin',
    'thats all',
    'that is all',
    'stop listening',
  }.contains(_plainWords(heard));
}

enum VoiceState {
  starting,
  noMic,
  noLogin,
  listening,
  typing,
  hearing,
  thinking,
  speaking,

  /// The panel answered one question and turned the microphone off. The
  /// mic button listens again.
  done,
}

/// The server finished the reply, and it is an error (the model failed).
class KevinFailed implements Exception {}

class VoiceScreen extends StatefulWidget {
  const VoiceScreen({
    super.key,
    required this.api,
    required this.onSignedOut,
    this.conversationId,
    this.parentMessageId,
    this.onChat,
    this.panel = false,
    this.onClose,
  });

  /// Null only in the panel: nobody is signed in on this phone.
  final Api? api;
  final VoidCallback onSignedOut;

  /// The small panel of the phone's assistant button, over the app that is
  /// open, in place of the full screen. The panel can also take typed words,
  /// it closes by itself when nobody talks, and on a locked phone it keeps a
  /// private answer until the phone is unlocked.
  final bool panel;

  /// Closes the screen. Without it, the screen goes back one step.
  final VoidCallback? onClose;

  /// How long the panel listens to a silent room before it closes.
  static Duration quiet = const Duration(seconds: 12);

  /// The chat to go on with, and its last message. Null starts a new chat.
  final String? conversationId, parentMessageId;

  /// Told the id of the chat, when the talk made a new one.
  final ValueChanged<String>? onChat;

  /// Makes the thing that listens and plays. A test puts a fake one here.
  static VoiceDevice Function() device = PhoneVoice.new;

  /// Makes the live camera. A test puts a fake one here.
  static LiveEye Function() eye = PhoneEye.new;

  /// Takes the picture of the app under the panel. A test puts a fake here.
  static Future<Photo?> Function() screen = takeScreen;

  /// How often the app asks if Kevin's answer is ready.
  static Duration askEvery = const Duration(milliseconds: 700);

  @override
  State<VoiceScreen> createState() => _VoiceState();
}

class _VoiceState extends State<VoiceScreen> with WidgetsBindingObserver {
  late final VoiceDevice device = VoiceScreen.device();
  VoiceState state = VoiceState.starting;
  StreamSubscription<Uint8List>? _mic;
  Ear _ear = Ear();
  String heard = '', said = '', trouble = '';

  /// Store cards in the shown answer (app_card.dart), and those of the
  /// answer being fetched, shown together with its words.
  List<AppCard> apps = const [], _apps = const [];

  /// The weather card of Kevin's answer, and of the one on its way.
  WeatherCard? weather, _weather;

  /// The place card of Kevin's answer, and of the one on its way.
  PlaceCard? place, _place;

  /// What Kevin wants to do, from the shown answer and the one on its way.
  List<String> proposals = const [], _proposals = const [];
  late String? _chat = widget.conversationId;
  late String? _parent = widget.parentMessageId;

  /// Goes up when the talk is stopped or starts again. A step that is still
  /// on its way sees that the number changed, and does nothing more.
  int _turn = 0;

  /// The chat is in the Home list (home_chats.dart).
  bool _archived = false;

  /// What the last answer asked the music app to do.
  List<MusicStep> _music = const [];

  /// The tools the last answer used: a locked phone shows only some.
  List<String> _tools = const [];

  bool _open = true;

  /// Kevin's answer to typed words is only shown (settings.dart).
  bool _quietWhenTyped = false;

  /// The shown answer was not spoken. It can be long, with Markdown.
  bool _saidSilently = false;

  /// Set while a sound may be a person who talks over Kevin. It completes
  /// when that is decided: he goes on, or a new turn started.
  Completer<void>? _interruption;

  /// The person can talk over Kevin now: the microphone is on.
  bool _canInterrupt = false;

  /// This phone took Kevin's own voice for a person. Then only a tap stops
  /// him, until the screen opens again.
  bool _hearsHimself = false;

  /// The sentence that Kevin says now. Empty until his voice starts.
  String _sentence = '';

  /// The live camera, while it is on. Only in the full screen.
  LiveEye? _eye;
  bool _eyeOn = false, _eyeBusy = false;

  /// The app under the panel. It goes with the next question when
  /// [_screenGoes], or when the words ask about the screen.
  Photo? _screen;
  bool _screenGoes = false;
  late final Future<Photo?> _screenComes = VoiceScreen.screen();

  Api get api => widget.api!;
  final _input = TextEditingController();
  final _focus = FocusNode();
  Timer? _quiet;

  void _close() {
    if (!_open) return;
    if (widget.onClose != null) {
      widget.onClose!();
    } else if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  /// The person taps the box to type: the phone stops listening.
  void _boxChanged() {
    if (!_focus.hasFocus || state == VoiceState.typing) return;
    if (widget.api == null) return;
    _turn++;
    _stopMic();
    device.stopPlaying().catchError((_) {});
    _show(() => state = VoiceState.typing);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focus.addListener(_boxChanged);
    unawaited(WakeWord.talkStarted());
    Store.quietWhenTyped().then((quiet) => _quietWhenTyped = quiet);
    if (widget.panel && widget.api != null) {
      _screenComes.then((screen) => _show(() => _screen = screen));
    }
    _start();
  }

  @override
  void dispose() {
    _open = false;
    _turn++;
    WidgetsBinding.instance.removeObserver(this);
    _eye?.stop().catchError((_) {});
    _quiet?.cancel();
    _focus.dispose();
    _mic?.cancel();
    device.stopListening().catchError((_) {});
    device.stopPlaying().catchError((_) {});
    device.dispose();
    unawaited(WakeWord.talkEnded());
    super.dispose();
  }

  void _show(VoidCallback change) {
    if (_open && mounted) setState(change);
  }

  /// The app goes to the background: the camera turns off. The person turns
  /// it on again with the button.
  @override
  void didChangeAppLifecycleState(AppLifecycleState now) {
    if (now == AppLifecycleState.hidden || now == AppLifecycleState.paused) {
      if (_eyeOn) _eyeOff();
    }
  }

  /// The camera button: turns the live camera on or off.
  Future<void> _toggleEye() async {
    if (_eyeBusy || widget.api == null) return;
    _eyeBusy = true;
    try {
      if (_eyeOn) return await _eyeOff();
      final eye = _eye ??= VoiceScreen.eye();
      final no = await eye.start().catchError(
        (_) => 'I cannot use the camera.',
      );
      if (!_open) return await eye.stop();
      _show(() {
        if (no == null) {
          _eyeOn = true;
          trouble = '';
        } else {
          trouble = no;
        }
      });
    } finally {
      _eyeBusy = false;
    }
  }

  /// The other-camera button. When no camera opens, the camera is off.
  Future<void> _flipEye() async {
    final eye = _eye;
    if (_eyeBusy || !_eyeOn || eye == null) return;
    _eyeBusy = true;
    try {
      final no = await eye.flip().catchError((_) => 'I cannot use the camera.');
      _show(() {
        if (no != null) trouble = no;
        if (!eye.on) _eyeOn = false;
      });
    } finally {
      _eyeBusy = false;
    }
  }

  Future<void> _eyeOff() async {
    _show(() => _eyeOn = false);
    await _eye?.stop().catchError((_) {});
  }

  /// The screen for a question that needs it, else null.
  Future<Photo?>? _screenFor(String words) {
    if (!widget.panel) return null;
    if (!_screenGoes && !asksAboutScreen(words)) return null;
    return _screenComes;
  }

  /// Puts the frame on the server. -> what [Api.send] needs, or null when
  /// there is no frame: then the words go alone, and the screen says so.
  Future<List<Map<String, dynamic>>?> _seen(Future<Photo?> look) async {
    try {
      final photo = await look;
      if (photo != null) return [await api.sendPhoto(photo)];
    } on SignedOut {
      rethrow;
    } catch (_) {
      // Below: the words go without the frame.
    }
    _show(() => trouble = 'I could not see this time.');
    return null;
  }

  Future<void> _start() async {
    if (widget.api == null) return _show(() => state = VoiceState.noLogin);
    if (!phoneParts.value.mic) return _show(() => state = VoiceState.typing);
    final ok = await device.allowed().catchError((_) => false);
    if (!_open) return;
    if (!ok) return _show(() => state = VoiceState.noMic);
    await _listen();
  }

  Future<void> _listen() async {
    // Microphone off in Settings: type only, and never ask the phone for it.
    if (!phoneParts.value.mic) return _show(() => state = VoiceState.typing);
    final turn = ++_turn;
    _ear = Ear();
    try {
      final sound = await device.listen();
      if (turn != _turn) return;
      _show(() => state = VoiceState.listening);
      if (widget.panel) {
        // A panel that hears nothing does not keep the microphone on.
        _quiet?.cancel();
        _quiet = Timer(VoiceScreen.quiet, () {
          if (turn == _turn && state == VoiceState.listening && !_ear.talking) {
            _close();
          }
        });
      }
      _mic = sound.listen((part) {
        final sentence = _ear.hear(part);
        _show(() {}); // the ring around Kevin follows the sound
        if (sentence != null) _heard(sentence, turn);
      });
    } catch (_) {
      _show(() => state = VoiceState.noMic);
    }
  }

  /// Listens while Kevin talks, so the person can talk over him. Without a
  /// microphone he just talks: a tap still stops him.
  Future<void> _listenForInterruption(int turn) async {
    if (!phoneParts.value.mic || _hearsHimself) return;
    final roomLoudness = _ear.roomLoudness;
    try {
      final sound = await device.listen(whileKevinTalks: true);
      if (turn != _turn) {
        // Stopped while the microphone was starting. In these two states
        // nothing else uses it.
        if (state == VoiceState.typing || state == VoiceState.done) {
          await device.stopListening();
        }
        return;
      }
      _ear = Ear.whileKevinTalks(roomLoudness: roomLoudness);
      _show(() => _canInterrupt = true);
      _mic = sound.listen((part) => _hearOverKevin(part, turn));
    } catch (_) {
      // Above: a tap still stops him.
    }
  }

  void _hearOverKevin(Uint8List part, int turn) {
    if (turn != _turn) return;
    // The Ear learns first how loud Kevin is, so it must not hear the quiet
    // before his voice.
    if (_sentence.isEmpty) return;
    final sentence = _ear.hear(part);
    if (_ear.talking && _interruption == null) {
      // Kevin stops at once. What was said is looked at after that.
      _interruption = Completer<void>();
      device.stopPlaying().catchError((_) {});
      _show(() => state = VoiceState.listening);
    }
    if (_interruption == null) return;
    if (sentence != null) {
      _heard(sentence, turn, overKevin: true);
    } else if (!_ear.talking) {
      _goOnTalking(); // a cough or a door
    } else {
      _show(() {}); // the ring around Kevin follows the sound
    }
  }

  /// It was no person: Kevin says his sentence again, and the rest. He does
  /// not listen during it, so a noisy room stops him one time at most.
  Future<void> _goOnTalking() async {
    final turn = _turn;
    await _stopMic();
    if (turn != _turn) return;
    _show(() => state = VoiceState.speaking);
    _endInterruption();
  }

  void _endInterruption() {
    _interruption?.complete();
    _interruption = null;
  }

  Future<void> _stopMic() async {
    _quiet?.cancel();
    _canInterrupt = false;
    // Not awaited: this is called from inside the stream's own handler,
    // and there the end of the stream can wait for the handler to return.
    unawaited(_mic?.cancel());
    _mic = null;
    try {
      await device.stopListening();
    } catch (_) {
      // A microphone that is already off is fine.
    }
  }

  /// [overKevin]: the person said it while Kevin talked.
  Future<void> _heard(
    Uint8List sentence,
    int turn, {
    bool overKevin = false,
  }) async {
    if (turn != _turn) return;
    await _stopMic();
    // The frame is taken now, at the end of the sentence, while the server
    // turns the sound into words.
    final look = _eyeOn ? _eye?.frame() : null;
    look?.ignore(); // a turn that is given up does not use it
    _show(() {
      state = VoiceState.hearing;
      trouble = '';
    });
    String words;
    try {
      words = await api.hear(sentence);
    } on SignedOut {
      if (_open) widget.onSignedOut();
      return;
    } catch (_) {
      if (turn != _turn) return;
      _show(() => trouble = 'I could not reach the server. Say it again.');
      final listening = _listen(); // a new turn: Kevin does not go on
      _endInterruption();
      return listening;
    }
    if (turn != _turn) return;
    // A noise that is not words comes back empty, or as one letter.
    final isNoise = words.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').length < 2;
    if (overKevin) return _heardOverKevin(words, look, isNoise: isNoise);
    if (isNoise) return _listen();
    await _reply(words, turn, look: look, askedAloud: true);
  }

  /// Decides what [words] said over Kevin mean: a noise or his own voice (he
  /// goes on), "stop" (he is quiet), or something new to answer.
  Future<void> _heardOverKevin(
    String words,
    Future<Photo?>? look, {
    required bool isNoise,
  }) async {
    if (isNoise) return _goOnTalking();
    if (saysBeQuiet(words)) {
      final quiet = _beQuiet();
      _endInterruption();
      return quiet;
    }
    if (isKevinsOwnVoice(words, _sentence)) {
      _hearsHimself = true;
      return _goOnTalking();
    }
    final turn = ++_turn;
    _endInterruption();
    await _reply(words, turn, look: look, askedAloud: true);
  }

  /// True once the server took the words of this turn, or did what they ask.
  bool _reachedServer = false;

  /// Words from the keyboard, in the panel.
  Future<void> _typed(String text) async {
    final words = text.trim();
    if (words.isEmpty || widget.api == null) return;
    final turn = ++_turn;
    _input.clear();
    _focus.unfocus();
    await _stopMic();
    await device.stopPlaying().catchError((_) {});
    _show(() => trouble = '');
    _reachedServer = false;
    await _reply(words, turn, silent: _quietWhenTyped);
    if (turn == _turn && trouble.isNotEmpty && !_reachedServer) {
      _putBack(words);
    }
  }

  /// Puts typed words that never reached the server back in the box, with
  /// the Send button next to them, for one more try.
  void _putBack(String words) {
    _show(() {
      _input.text = words;
      heard = '';
      state = VoiceState.typing;
    });
  }

  /// Kevin answers [words], says the answer, and does what it asks for.
  /// [look]: the camera frame that goes with the words. Without one, the panel
  /// sends the screen when they need it. [silent]: the answer is only shown.
  /// [askedAloud]: the microphone was in use for the question, so it may also
  /// be on during the answer.
  Future<void> _reply(
    String words,
    int turn, {
    Future<Photo?>? look,
    bool silent = false,
    bool askedAloud = false,
  }) async {
    try {
      _show(() {
        heard = words;
        said = '';
        apps = const [];
        weather = null;
        place = null;
        proposals = const [];
      });
      if (saysGoodbye(words)) return await _bye(turn, silent: silent);
      _show(() => state = VoiceState.thinking);
      final seen = look ?? _screenFor(words);
      final answer = await _answerFor(words, turn, seen, silent: silent);
      if (turn != _turn || answer == null) return;
      // Asked on an open phone that locked since: an answer that used a
      // tool can hold private things, so it waits for the unlock.
      if (!safeOnLockScreen(_tools) && await phoneLocked()) {
        const words = 'Unlock your phone, and I will tell you.';
        if (!await _waitForUnlock(turn, words)) return;
      }
      _show(() {
        said = answer;
        _saidSilently = silent;
        apps = _apps;
        weather = _weather;
        place = _place;
        proposals = _proposals;
        state = silent ? VoiceState.done : VoiceState.speaking;
      });
      // Never before the lock check above.
      unawaited(actAtOnce(api, _proposals));
      final steps = _music;
      _music = const [];
      // Before the speech: a timer must not start late, or never when the
      // person stops Kevin.
      final problem = await runStepsBeforeSpeech(steps);
      if (turn != _turn) return;
      if (problem != null) {
        _show(() => trouble = problem);
      } else if (steps.any((step) => step.opensClock)) {
        _close();
        return;
      }
      if (!silent) {
        try {
          // The answer says that it is done, so the problem is said instead.
          await _speak(
            problem ?? answer,
            turn,
            keepTrouble: problem != null,
            canInterrupt: askedAloud,
          );
        } finally {
          if (turn == _turn) await _stopMic();
        }
      }
      if (turn != _turn) return;
      // Music fills the room: the phone would hear it as talk. So when music
      // starts (or another app comes to the front), the spoken talk ends.
      if (steps.isNotEmpty) {
        final no = await runStepsAfterSpeech(steps);
        if (no != null) {
          _show(() => trouble = no);
        } else if (steps.any((s) => s.starts)) {
          _close();
          return;
        }
      }
    } on SignedOut {
      if (_open) widget.onSignedOut();
      return;
    } on KevinFailed {
      if (turn != _turn) return;
      _show(
        () => trouble = widget.panel
            ? 'Kevin could not answer.'
            : 'Kevin could not answer. Say it again.',
      );
    } catch (_) {
      if (turn != _turn) return;
      // In the panel the line above already says "Tap the microphone to
      // ask again."
      _show(
        () => trouble = widget.panel
            ? 'I could not reach the server.'
            : 'I could not reach the server. Say it again.',
      );
    }
    if (turn != _turn) return;
    // The panel (the phone's assistant button) answers one question, then
    // turns the microphone off: it sits over another app, and a hot
    // microphone there would hear that app and the room. The mic button
    // listens again. The full voice talk goes on listening.
    if (widget.panel) {
      _show(() => state = VoiceState.done);
    } else {
      await _listen();
    }
  }

  /// Kevin's answer to [words]. On a locked phone only a safe ask runs: what
  /// the server's locked door allows (the weather, timers, alarms, lights and
  /// the like), or plain chat with no tools. Anything else waits for the
  /// unlock, and nothing of it is done before that. A [silent] answer is
  /// asked for in full; one to speak is asked for in short sentences.
  Future<String?> _answerFor(
    String words,
    int turn,
    Future<Photo?>? look, {
    required bool silent,
  }) async {
    // The full voice talk checks too: it can still hear the room for a
    // moment after the phone locks.
    final locked = await phoneLocked();
    if (!locked) return _ask(words, turn, look, silent: silent);
    // A call and the names in the contacts are for the owner only.
    final isCall = nameToCall(words) != null;
    final safeAnswer = isCall
        ? null
        : await _askLocked(words, turn, silent: silent);
    if (turn != _turn) return null;
    if (safeAnswer != null) return safeAnswer;
    const unlockWords = 'Unlock your phone, and I will do that.';
    if (!await _waitForUnlock(turn, unlockWords)) return null;
    return _ask(words, turn, look, silent: silent);
  }

  /// A locked phone's ask. Null when it needs the unlock: Kevin said so, or
  /// the server has no entry without tools.
  Future<String?> _askLocked(
    String words,
    int turn, {
    required bool silent,
  }) async {
    final quick = await api.quickLocked(words);
    if (turn != _turn) return null;
    if (quick != null) {
      _reachedServer = true;
      // Its tools are left out: the server already checked that this answer
      // is safe here, so it must not wait for the unlock.
      _forgetWhatTheLastAnswerUsed();
      _music = quick.steps;
      _weather = quick.weather;
      return quick.text;
    }
    final String id;
    try {
      // A chat of its own, never the open one: an earlier talk in that one
      // can hold private things.
      id = await api.send(words, spoken: !silent, locked: true);
      _reachedServer = true;
    } on NoLockedChat {
      return null;
    }
    final all = await _waitForReply(id, turn);
    if (all == null) return null;
    final reply = all.last;
    if (asksForUnlock(reply.text) || reply.tools.isNotEmpty) return null;
    _forgetWhatTheLastAnswerUsed();
    return reply.text;
  }

  void _forgetWhatTheLastAnswerUsed() {
    _music = const [];
    _tools = const [];
    _apps = const [];
    _weather = null;
    _place = null;
    _proposals = const [];
  }

  /// Asks for the unlock, saying [words], and waits up to a minute. False
  /// when the turn ended or the phone stayed locked.
  Future<bool> _waitForUnlock(int turn, String words) async {
    _show(() => trouble = words);
    await askUnlock();
    for (var i = 0; await phoneLocked(); i++) {
      if (turn != _turn) return false;
      if (i >= 60) {
        _close();
        return false;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    if (turn != _turn) return false;
    _show(() => trouble = '');
    return true;
  }

  /// The chat [id] once Kevin's reply is saved in it: all its messages, the
  /// reply last. Null when the turn ended first.
  Future<List<Message>?> _waitForReply(String id, int turn) async {
    final end = DateTime.now().add(const Duration(minutes: 5));
    while (DateTime.now().isBefore(end)) {
      await Future<void>.delayed(VoiceScreen.askEvery);
      if (turn != _turn) return null;
      // After a model error the server says "working" for about 100 s
      // (it tries again), then saves the reply as failed.
      if (await api.replying(id)) continue;
      final all = await api.messages(id);
      if (replyFailed(all)) throw KevinFailed();
      final last = all.isEmpty ? null : all.last;
      // The server can say "done" a moment before the text is saved.
      if (last != null && !last.fromUser && last.text.isNotEmpty) return all;
    }
    throw TimeoutException('Kevin did not answer');
  }

  /// Sends the words to Kevin and waits for his answer.
  Future<String?> _ask(
    String words,
    int turn,
    Future<Photo?>? look, {
    required bool silent,
  }) async {
    final files = look == null ? null : await _seen(look);
    if (turn != _turn) return null;
    if (files == null) {
      // A call, the weather, the clock or the house: about a second, without
      // the model.
      final said = await callAnswer(words) ?? await api.quick(words);
      if (turn != _turn) return null;
      if (said != null) {
        _reachedServer = true;
        final chat = _chat;
        // Saved into the chat when it exists; a new chat cannot be made
        // without the model, so then the answer is only heard.
        if (chat != null) {
          _parent =
              await api.saveQuick(
                chat,
                parentMessageId: _parent,
                ask: words,
                answer: said,
              ) ??
              _parent;
        }
        _music = said.steps;
        _tools = said.tools;
        _apps = const [];
        _weather = said.weather;
        _place = null;
        _proposals = const [];
        return said.text;
      }
    }
    final id = await api.send(
      words,
      conversationId: _chat,
      parentMessageId: _parent,
      spoken: !silent,
      files: files,
    );
    _reachedServer = true;
    // The chat has the screen now, so the next question goes without it.
    if (files != null) _show(() => _screenGoes = false);
    if (_chat != id) widget.onChat?.call(id);
    _chat = id;
    final all = await _waitForReply(id, turn);
    // The answer can have set a reminder.
    unawaited(refreshReminders(api));
    if (all == null) return null;
    final last = all.last;
    _parent = last.id;
    _music = last.music;
    _tools = last.tools;
    unawaited(tellKevinTasks(last.tools));
    _apps = last.apps;
    _weather = last.weather;
    _place = last.place;
    _proposals = last.proposals;
    // "Turn on the lights" goes to the Home list (home_chats.dart).
    unawaited(
      sortChat(api, id, all, archived: _archived).then((v) => _archived = v),
    );
    return last.text;
  }

  /// Says the answer, one sentence after the other. The sound of the next
  /// sentence is made while this one plays. [keepTrouble]: a timer was not
  /// set, and those words matter more than why there is no sound.
  /// [canInterrupt]: the person can talk over him.
  Future<void> _speak(
    String answer,
    int turn, {
    required bool keepTrouble,
    required bool canInterrupt,
  }) async {
    _interruption = null;
    _sentence = '';
    final parts = sentences(answer);
    if (parts.isEmpty) return;
    Future<Uint8List>? next = api.say(parts[0]);
    next.ignore(); // an error is seen below, where it is awaited
    // The microphone starts while the first sound is made, to lose no time.
    if (canInterrupt) await _listenForInterruption(turn);
    for (var i = 0; i < parts.length && next != null; i++) {
      final sound = await next;
      next = i + 1 < parts.length ? api.say(parts[i + 1]) : null;
      // An answer that is never played must not end as an unseen error.
      next?.ignore();
      if (turn != _turn) return;
      _sentence = parts[i];
      try {
        await _playToTheEnd(sound, turn);
      } catch (_) {
        // The answer is on the screen. Say why there is no sound, and go on.
        if (!keepTrouble) {
          _show(
            () => trouble =
                'I could not play the sound. '
                'My answer is on the screen.',
          );
        }
        return;
      }
      if (turn != _turn) return;
    }
  }

  /// Plays one sentence. When a noise stopped it, it plays from its start
  /// again. Also ends when the turn ends.
  Future<void> _playToTheEnd(Uint8List sound, int turn) async {
    while (true) {
      // The person can also start to talk between two sentences.
      await _interruption?.future;
      if (turn != _turn) return;
      await device.play(sound);
      if (_interruption == null) return;
    }
  }

  Future<void> _bye(int turn, {required bool silent}) async {
    if (silent) return _close();
    _show(() {
      said = 'Okay. Bye!';
      state = VoiceState.speaking;
    });
    try {
      await device.play(await api.say('Okay. Bye!'));
    } catch (_) {
      // No sound is fine: the screen closes anyway.
    }
    if (turn == _turn) _close();
  }

  /// A tap on Kevin while he talks: he stops.
  Future<void> _interrupt() async {
    if (state != VoiceState.speaking) return;
    await _beQuiet();
  }

  /// Kevin stops talking. The full talk listens again; the panel stays quiet
  /// (its microphone is on only when asked), and the mic button listens again.
  Future<void> _beQuiet() async {
    _turn++;
    await device.stopPlaying().catchError((_) {});
    await _stopMic();
    if (widget.panel) {
      _show(() => state = VoiceState.done);
    } else {
      await _listen();
    }
  }

  String get _words => switch (state) {
    VoiceState.starting => 'One moment...',
    VoiceState.noMic => 'I cannot use the microphone.',
    VoiceState.noLogin => 'Open the Kevin app and sign in first.',
    VoiceState.typing => 'Type your question.',
    VoiceState.listening =>
      _ear.talking
          ? 'I hear you...'
          : _eyeOn
          ? 'Show me, and talk to me.'
          : 'I listen. Talk to me.',
    VoiceState.hearing => 'One moment...',
    VoiceState.thinking => 'Kevin thinks...',
    VoiceState.speaking =>
      _canInterrupt
          ? 'Kevin talks. Talk or tap him to stop him.'
          : 'Kevin talks. Tap him to stop him.',
    VoiceState.done =>
      phoneParts.value.mic
          ? 'Tap the microphone to ask again.'
          : 'Type to ask again.',
  };

  /// The mic button of the panel: listen again, from any state.
  Future<void> _again() async {
    _focus.unfocus();
    _turn++;
    await _stopMic();
    await device.stopPlaying().catchError((_) {});
    _show(() {
      said = '';
      apps = const [];
      weather = null;
      place = null;
      proposals = const [];
      trouble = '';
    });
    await _listen();
  }

  /// The cards under Kevin's answer in the panel.
  List<Widget> _panelCards() => [
    for (final a in apps)
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: AppCardView(a, onOpened: _close),
      ),
    if (weather != null)
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: WeatherCardView(weather!),
      ),
    if (place != null)
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: PlaceCardView(api, place!, onOpened: _close),
      ),
    for (final id in proposals)
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: ProposalCard(api, id, key: ValueKey(id)),
      ),
  ];

  /// The button that sends the screen with the next question. A second tap
  /// takes it off again.
  Widget _screenButton() => Semantics(
    button: true,
    child: GestureDetector(
      onTap: () => _show(() => _screenGoes = !_screenGoes),
      child: _screenGoes
          ? const Tag('Screen added', icon: Icons.check, kind: TagKind.green)
          : const Tag('Ask about screen', icon: Icons.screenshot_outlined),
    ),
  );

  /// A silent answer in the panel: it can be long, so it scrolls together
  /// with its cards. It gets at most half of the screen, and less when the
  /// keyboard needs the room.
  Widget _silentAnswer(BuildContext context) => Flexible(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height / 2,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [KevinMarkdown(said), ..._panelCards()],
        ),
      ),
    ),
  );

  /// The panel of the phone's assistant button: a sheet at the bottom, over
  /// the app that is open. Kevin looks over its top edge.
  Widget _panel(BuildContext context) {
    final k = KevinColors.of(context);
    final busy = state == VoiceState.hearing || state == VoiceState.thinking;
    final listening = state == VoiceState.listening;
    final typing = state == VoiceState.typing;
    final showsSilentAnswer = said.isNotEmpty && _saidSilently;
    // The weather card is taller than a store card, and its hours are at the
    // bottom of it. A proposal has its buttons there.
    final hasTallCard =
        weather != null || place != null || proposals.isNotEmpty;
    final cardShare = hasTallCard ? 0.52 : 0.32;
    final kevin = busy
        ? const KevinThinking(size: 140)
        : KevinAvatar(
            size: 140,
            shadow: false,
            move: switch (state) {
              VoiceState.listening => KevinMove.listen,
              VoiceState.speaking => KevinMove.talk,
              VoiceState.starting => KevinMove.wave,
              _ => KevinMove.idle,
            },
          );
    final sheet = Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: BoxDecoration(
        color: k.bg,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: k.coral.withValues(alpha: 0.35), width: 3),
        boxShadow: [
          BoxShadow(
            color: k.coral.withValues(alpha: 0.35),
            blurRadius: 30,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (listening)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              // The bars grow with the sound of your voice.
              child: Row(
                children: [
                  for (final w in const [.4, .8, 1.0, .6, .9, .5, .7, .3])
                    Container(
                      width: 7,
                      height: 8 + 22 * w * _ear.level.clamp(0.0, 1.0),
                      margin: const EdgeInsets.only(right: 5),
                      decoration: BoxDecoration(
                        color: k.coral,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
            ),
          if (heard.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                heard,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: k.soft,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (showsSilentAnswer)
            _silentAnswer(context)
          else
            Text(
              said.isNotEmpty ? said : _words,
              maxLines: 7,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: said.isNotEmpty ? k.ink : k.soft,
                fontSize: 19,
                height: 1.3,
                fontWeight: FontWeight.w800,
              ),
            ),
          // Apps Kevin found: a tap opens the store, and the panel goes
          // away so the store is in front. The cards scroll inside a
          // limited height, so the box and the buttons below stay on
          // the sheet with several cards or with the keyboard open.
          if (!showsSilentAnswer && (apps.isNotEmpty || hasTallCard))
            ConstrainedBox(
              // A part of the height that is left above the keyboard.
              constraints: BoxConstraints(
                maxHeight: math.max(
                  0,
                  (MediaQuery.sizeOf(context).height -
                              MediaQuery.viewInsetsOf(context).bottom) *
                          cardShare -
                      70,
                ),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: _panelCards(),
                ),
              ),
            ),
          if (trouble.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                trouble,
                style: TextStyle(
                  color: k.coralDeep,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (state == VoiceState.noMic)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Allow the microphone for Kevin in the settings of the '
                'phone. You can type to me here.',
                style: TextStyle(color: k.soft, fontSize: 15),
              ),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              GestureDetector(
                onTap: () async {
                  await openKevin();
                  _close();
                },
                child: const Tag('Open Kevin', icon: Icons.open_in_new),
              ),
              if (_screen != null) _screenButton(),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 2, 6, 2),
            decoration: BoxDecoration(
              color: k.card,
              borderRadius: BorderRadius.circular(30),
              boxShadow: [BoxShadow(color: k.edge, offset: const Offset(0, 3))],
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    focusNode: _focus,
                    enabled: widget.api != null,
                    textInputAction: TextInputAction.send,
                    onSubmitted: _typed,
                    textCapitalization: TextCapitalization.sentences,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Ask Kevin',
                      hintStyle: TextStyle(
                        color: k.soft.withValues(alpha: 0.75),
                        fontWeight: FontWeight.w700,
                      ),
                      filled: false,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (typing)
                  RoundButton(
                    Icons.arrow_upward,
                    tooltip: 'Send',
                    onTap: () => _typed(_input.text),
                  )
                else if (listening || busy)
                  RoundButton(Icons.close, tooltip: 'Close', onTap: _close)
                else if (phoneParts.value.mic)
                  RoundButton(
                    Icons.mic,
                    tooltip: 'Talk to Kevin',
                    onTap: widget.api == null ? null : _again,
                  )
                else
                  RoundButton(Icons.close, tooltip: 'Close', onTap: _close),
              ],
            ),
          ),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // The open app shows behind, a little darker. A tap there closes.
          Positioned.fill(
            child: GestureDetector(
              onTap: _close,
              behavior: HitTestBehavior.opaque,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 250),
                builder: (_, v, _) =>
                    ColoredBox(color: Colors.black.withValues(alpha: 0.28 * v)),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                // The sheet slides up; then Kevin comes up from behind it.
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 1, end: 0),
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, child) => FractionalTranslation(
                    translation: Offset(0, v),
                    child: child,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 120, 10, 12),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: 14,
                          top: -104,
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 110, end: 0),
                            duration: const Duration(milliseconds: 650),
                            curve: Curves.easeOutBack,
                            builder: (_, v, child) => Transform.translate(
                              offset: Offset(0, v),
                              child: child,
                            ),
                            child: Tooltip(
                              message: 'Kevin',
                              child: GestureDetector(
                                onTap: _interrupt,
                                child: kevin,
                              ),
                            ),
                          ),
                        ),
                        sheet,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.panel) return _panel(context);
    final k = KevinColors.of(context);
    final text = Theme.of(context).textTheme;
    final busy = state == VoiceState.hearing || state == VoiceState.thinking;
    final ring = state == VoiceState.listening ? _ear.level : 0.0;
    // Kevin in a [box] of that many pixels. Smaller when the camera is on.
    Widget kevinAt(double box) => Center(
      child: Tooltip(
        message: 'Kevin',
        child: GestureDetector(
          onTap: _interrupt,
          child: SizedBox(
            width: box,
            height: box,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // The ring grows with the sound of your voice.
                Container(
                  width: box * 230 / 290 + 60 * ring,
                  height: box * 230 / 290 + 60 * ring,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: k.card.withValues(alpha: _ear.talking ? 0.85 : 0.5),
                  ),
                ),
                busy
                    ? KevinThinking(size: box * 200 / 290)
                    : KevinAvatar(
                        size: box * 200 / 290,
                        shadow: false,
                        move: switch (state) {
                          VoiceState.listening => KevinMove.listen,
                          VoiceState.speaking => KevinMove.talk,
                          _ => KevinMove.idle,
                        },
                      ),
              ],
            ),
          ),
        ),
      ),
    );
    return Scaffold(
      backgroundColor: k.peach,
      body: NarrowSafeArea(
        child: Column(
          children: [
            const Header('Talk with Kevin'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                children: [
                  if (_eyeOn) ...[
                    // What the camera sees, with a button for the other camera.
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 380),
                        child: Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(24),
                              child: _eye!.view(),
                            ),
                            Positioned(
                              right: 10,
                              bottom: 10,
                              child: RoundButton(
                                Icons.cameraswitch,
                                tooltip: 'Other camera',
                                onTap: _flipEye,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    kevinAt(130),
                  ] else
                    kevinAt(290),
                  const SizedBox(height: 10),
                  Text(
                    _words,
                    textAlign: TextAlign.center,
                    style: text.titleLarge?.copyWith(color: k.ink),
                  ),
                  if (state == VoiceState.noMic) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Allow the microphone for Kevin in the settings of '
                      'the phone. Then open this screen again.',
                      textAlign: TextAlign.center,
                      style: text.bodyMedium?.copyWith(color: k.soft),
                    ),
                  ],
                  if (state == VoiceState.speaking) ...[
                    const SizedBox(height: 6),
                    Text(
                      'No sound? Turn up the media volume of the phone.',
                      textAlign: TextAlign.center,
                      style: text.bodySmall?.copyWith(color: k.soft),
                    ),
                  ],
                  if (trouble.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      trouble,
                      textAlign: TextAlign.center,
                      style: text.bodyMedium?.copyWith(color: k.coralDeep),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (heard.isNotEmpty)
                    SoftCard(
                      onPeach: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Tag('You said', icon: Icons.mic),
                          const SizedBox(height: 8),
                          Text(heard, style: text.titleMedium),
                        ],
                      ),
                    ),
                  if (said.isNotEmpty)
                    SoftCard(
                      onPeach: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Tag(
                            'Kevin said',
                            icon: Icons.volume_up,
                            kind: TagKind.green,
                          ),
                          const SizedBox(height: 8),
                          Text(said, style: text.titleMedium),
                          if (apps.isNotEmpty ||
                              weather != null ||
                              place != null ||
                              proposals.isNotEmpty)
                            const SizedBox(height: 10),
                          // The talk ends when the store comes to the front,
                          // as it does when music starts.
                          for (final a in apps)
                            AppCardView(a, onOpened: _close),
                          if (weather != null) WeatherCardView(weather!),
                          if (place != null)
                            PlaceCardView(api, place!, onOpened: _close),
                          for (final id in proposals)
                            ProposalCard(api, id, key: ValueKey(id)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
              child: Row(
                children: [
                  if (phoneParts.value.camera) ...[
                    Expanded(
                      child: PushButton(
                        _eyeOn ? 'Camera off' : 'Show Kevin',
                        primary: false,
                        onTap: _toggleEye,
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: PushButton(
                      'Stop the talk',
                      primary: false,
                      onTap: _close,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
