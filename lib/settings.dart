// The settings page, and the two choices that change how the whole app
// looks: light or dark, and the size of the text.
//
// The page has, from top to bottom: the doors to the diary and to what Kevin
// remembers, when Kevin speaks, the look,
// nudges on this phone and the muted words, Kevin's memory, the camera and the microphone,
// "Hey Kevin", offline Kevin, voices, the account with the
// server address and Sign out, and the app version. Each choice is saved on
// the phone (store.dart). The muted words live on the server.
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';

import 'api.dart';
import 'demo_api.dart';
import 'look.dart';
import 'memory.dart';
import 'nudges.dart';
import 'offline_model_card.dart';
import 'reminders.dart';
import 'shared_login.dart';
import 'store.dart';
import 'voice.dart';
import 'wake_word.dart';
import 'wake_word_test_line.dart';
import 'widget_taps.dart';

/// How the app looks: the theme, and how big the text is.
class Looks {
  const Looks(this.theme, this.textScale);
  final ThemeMode theme;
  final double textScale;

  static const standard = Looks(ThemeMode.system, 1.0);
}

const themeNames = {
  ThemeMode.system: 'phone',
  ThemeMode.light: 'light',
  ThemeMode.dark: 'dark',
};

const textScales = {'small': 0.9, 'normal': 1.0, 'large': 1.2};

/// The looks of the app now. Both app windows listen to it.
final looks = ValueNotifier<Looks>(Looks.standard);

/// Reads the saved looks. A missing or unknown value keeps the standard one.
Future<void> loadLooks() async {
  var theme = ThemeMode.system;
  final savedTheme = await Store.look();
  for (final entry in themeNames.entries) {
    if (entry.value == savedTheme) theme = entry.key;
  }
  final savedSize = await Store.textSize();
  final scale = textScales[savedSize] ?? 1.0;
  looks.value = Looks(theme, scale);
}

/// Which phone parts Kevin may use. Off hides every button that needs the
/// part, so the app never asks the phone for that permission.
class PhoneParts {
  const PhoneParts({required this.mic, required this.camera});
  final bool mic, camera;

  static const all = PhoneParts(mic: true, camera: true);
}

/// The parts Kevin may use now. Both app windows read it.
final phoneParts = ValueNotifier<PhoneParts>(PhoneParts.all);

/// Reads the saved camera and microphone choices.
Future<void> loadPhoneParts() async {
  final micOff = await Store.micOff();
  final cameraOff = await Store.cameraOff();
  phoneParts.value = PhoneParts(mic: !micOff, camera: !cameraOff);
}

/// The phone's own text size, times the size chosen on the settings page.
Widget withTextSize(BuildContext context, Widget? child) {
  final page = child ?? const SizedBox.shrink();
  final chosen = looks.value.textScale;
  if (chosen == 1.0) return page;
  final phone = MediaQuery.textScalerOf(context);
  return MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TimesTextScaler(phone, chosen)),
    child: page,
  );
}

/// The phone's text scaler, times [factor]. Android 14 grows big letters
/// less than small ones; a plain linear scaler would lose that.
class TimesTextScaler extends TextScaler {
  const TimesTextScaler(this.phone, this.factor);
  final TextScaler phone;
  final double factor;

  @override
  double scale(double fontSize) => phone.scale(fontSize) * factor;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => phone.textScaleFactor * factor;

  @override
  bool operator ==(Object other) =>
      other is TimesTextScaler &&
      other.phone == phone &&
      other.factor == factor;

  @override
  int get hashCode => Object.hash(phone, factor);
}

/// The app version from Android, like "3.6.3". A test puts a fake one here.
Future<String?> Function() appVersion = _askPhoneForVersion;

Future<String?> _askPhoneForVersion() async {
  try {
    return await const MethodChannel('io.github.kevin_the_llm.kevin/music')
        .invokeMethod<String>('version');
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

/// The space around a choice bar on a card: the card has its own sides.
const _barSpace = EdgeInsets.only(top: 8, bottom: 12);

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.api,
    required this.onSignedOut,
    this.onOpenDiary,
  });
  final Api api;
  final VoidCallback onSignedOut;
  final VoidCallback? onOpenDiary;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  bool aloud = false;
  bool quietWhenTyped = false;
  bool nudgesOn = true;

  /// False when Android does not let the app ring at the exact minute.
  bool ringsOnTime = true;
  String? email;
  String? version;

  /// Null while the muted words load.
  List<String>? muted;
  String? mutedTrouble;

  /// The muted word whose Unmute is on its way, so a double tap sends once.
  String? unmuting;

  /// True for an account that is not one of the server's owners: muted
  /// words and quiet hours are only for owners, so those parts are not shown.
  bool ownersOnly = false;

  /// Null while Kevin's voices load.
  VoiceChoice? voices;
  String? voiceTrouble;
  bool voiceLoadFailed = false, voiceBusy = false;

  /// The voice being played as a sample, or null.
  String? listening;
  VoiceDevice? _speaker;

  /// Goes up to drop a Listen sample that has not played yet.
  int _sample = 0;

  /// True when Kevin may remember what this person writes to him. Null when
  /// the server has no inbox: then the page shows nothing about it.
  bool? remembers;
  String? remembersTrouble;
  bool remembersBusy = false;

  /// Null while the weather place loads.
  WeatherPlace? place;
  String? placeTrouble;
  bool placeLoadFailed = false, placeBusy = false;

  /// Counts save attempts: each one gets a new error line, so a screen
  /// reader also says the same error twice in a row.
  int placeAttempt = 0;
  final _zip = TextEditingController();

  /// True after a load of that part failed: only then "Try again" shows.
  bool mutedLoadFailed = false, quietLoadFailed = false;

  /// Null while the quiet hours load.
  QuietHours? quiet;
  String? quietTrouble;

  /// True while a change of the quiet hours is on its way.
  bool quietBusy = false;

  WakeWordMode wakeWordMode = WakeWordMode.off;

  bool canHearWakeWord = false;

  /// Android runs the wake word only for the phone's chosen assistant.
  bool isAssistant = false;
  String? wakeWordTrouble;

  /// True while Sign out waits for the server: a second tap does nothing.
  bool signingOut = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadWakeWord();
    _loadPhoneChoices();
    _loadRingsOnTime();
    _loadVersion();
    _loadAccount();
    _loadMuted();
    _loadQuiet();
    _loadPlace();
    _loadVoices();
    _loadRemembers();
  }

  Future<void> _loadRemembers() async {
    try {
      final switches = await widget.api.memorySwitches();
      if (mounted) setState(() => remembers = switches[chatSource]);
    } catch (_) {
      // An older server. A lost login shows with the other parts.
    }
  }

  Future<void> _setRemembers(bool on) async {
    if (remembersBusy) return;
    setState(() => remembersBusy = true);
    try {
      final switches = await widget.api.setMemorySwitch(chatSource, on);
      if (!mounted) return;
      setState(() {
        remembers = switches[chatSource];
        remembersTrouble = null;
      });
    } on SignedOut {
      _signedOut();
    } catch (_) {
      if (mounted) {
        setState(() => remembersTrouble = 'That was not saved. Try again.');
      }
    } finally {
      if (mounted) setState(() => remembersBusy = false);
    }
  }

  /// Back from the phone's settings: Kevin may be the assistant now.
  @override
  void didChangeAppLifecycleState(AppLifecycleState now) {
    if (now != AppLifecycleState.resumed) return;
    _loadWakeWord();
    _loadRingsOnTime();
  }

  /// Again after Android's own page, where the person can change it.
  Future<void> _loadRingsOnTime() async {
    final allowed = await canRingOnTime();
    if (mounted) setState(() => ringsOnTime = allowed);
  }

  Future<void> _loadWakeWord() async {
    final supported = await WakeWord.isSupported();
    final savedMode = await WakeWord.mode();
    final chosen = await WakeWord.isAssistant();
    if (!mounted) return;
    setState(() {
      canHearWakeWord = supported;
      wakeWordMode = savedMode;
      isAssistant = chosen;
    });
  }

  Future<void> _loadQuiet() async {
    try {
      final hours = await widget.api.quietHours();
      if (!mounted) return;
      setState(() {
        quiet = hours;
        quietTrouble = null;
        quietLoadFailed = false;
      });
    } on NotForThisAccount {
      if (mounted) setState(() => ownersOnly = true);
    } on SignedOut {
      _signedOut();
    } catch (_) {
      if (mounted) {
        setState(() {
          quietTrouble = 'The app cannot get your quiet hours now.';
          quietLoadFailed = true;
        });
      }
    }
  }

  /// Saves new quiet hours. [change] calls the server; a failure keeps the
  /// old hours on the screen and says so.
  Future<void> _changeQuiet(Future<QuietHours> Function() change) async {
    if (quietBusy) return;
    setState(() => quietBusy = true);
    try {
      final hours = await change();
      if (!mounted) return;
      setState(() {
        quiet = hours;
        quietTrouble = null;
      });
    } on SignedOut {
      _signedOut();
    } catch (_) {
      if (mounted) {
        setState(
          () => quietTrouble =
              'The app could not save your quiet '
              'hours. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => quietBusy = false);
    }
  }

  Future<void> _loadPhoneChoices() async {
    final savedAloud = await Store.aloud();
    final savedQuiet = await Store.quietWhenTyped();
    final savedOff = await Store.nudgesOff();
    if (!mounted) return;
    setState(() {
      aloud = savedAloud;
      quietWhenTyped = savedQuiet;
      nudgesOn = !savedOff;
    });
  }

  Future<void> _loadVersion() async {
    final found = await appVersion();
    if (mounted) setState(() => version = found);
  }

  Future<void> _loadAccount() async {
    try {
      final found = await widget.api.accountEmail();
      if (mounted) setState(() => email = found);
    } on SignedOut {
      _signedOut();
    } catch (_) {
      // The page works without it: the line says "Signed in".
    }
  }

  Future<void> _loadMuted() async {
    try {
      final words = await widget.api.mutedWords();
      if (!mounted) return;
      setState(() {
        muted = [
          for (final word in words)
            if (_shown(word).isNotEmpty) word,
        ];
        mutedTrouble = null;
        mutedLoadFailed = false;
      });
    } on NotForThisAccount {
      if (mounted) setState(() => ownersOnly = true);
    } on SignedOut {
      _signedOut();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        muted = const [];
        mutedTrouble = 'The app cannot get the muted words now.';
        mutedLoadFailed = true;
      });
    }
  }

  Future<void> _loadPlace() async {
    try {
      final found = await widget.api.weatherPlace();
      if (!mounted) return;
      setState(() {
        place = found;
        placeTrouble = null;
        placeLoadFailed = false;
      });
    } on NotForThisAccount {
      if (mounted) setState(() => ownersOnly = true);
    } on SignedOut {
      _signedOut();
    } catch (_) {
      if (mounted) {
        setState(() {
          placeTrouble = 'The app cannot get your weather place now.';
          placeLoadFailed = true;
        });
      }
    }
  }

  /// Saves a new weather place. [change] calls the server; a wrong ZIP code
  /// or a failure keeps the old place and says why.
  Future<void> _changePlace(Future<WeatherPlace> Function() change) async {
    if (placeBusy) return;
    setState(() {
      placeBusy = true;
      placeAttempt++;
      placeTrouble = null; // an old error is not read out again
    });
    try {
      final found = await change();
      if (!mounted) return;
      setState(() {
        place = found;
        placeTrouble = null;
        placeLoadFailed = false;
      });
      _zip.clear();
    } on SignedOut {
      _signedOut();
    } on ApiError catch (e) {
      if (mounted) setState(() => placeTrouble = _placeError(e.status));
    } catch (_) {
      if (mounted) {
        setState(
          () => placeTrouble =
              'The app could not save your weather '
              'place. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => placeBusy = false);
    }
  }

  static String _placeError(int status) {
    if (status == 400) return 'Type the 5 digits of a US ZIP code.';
    if (status == 404) return 'Kevin does not know that ZIP code.';
    return 'The app could not save your weather place. Try again.';
  }

  /// An error line of the weather card, read out when it appears: its own
  /// node, new for each attempt.
  Widget _placeErrorLine(String text) => Semantics(
    key: ValueKey(placeAttempt),
    container: true,
    liveRegion: true,
    child: Padding(padding: const EdgeInsets.only(top: 6), child: Text(text)),
  );

  void _saveZip() {
    FocusScope.of(context).unfocus();
    final zip = _zip.text.trim();
    if (!RegExp(r'^[0-9]{5}$').hasMatch(zip)) {
      setState(() {
        placeTrouble = _placeError(400);
        placeAttempt++;
      });
      return;
    }
    _changePlace(() => widget.api.setWeatherPlace(zip));
  }

  Future<void> _loadVoices() async {
    try {
      final found = await widget.api.voiceChoice();
      if (!mounted) return;
      setState(() {
        voices = found;
        voiceTrouble = null;
        voiceLoadFailed = false;
      });
    } on SignedOut {
      _signedOut();
    } catch (_) {
      if (mounted) {
        setState(() {
          voiceTrouble = "The app cannot get Kevin's voices now.";
          voiceLoadFailed = true;
        });
      }
    }
  }

  Future<void> _chooseVoice(String id) async {
    if (voiceBusy || voices?.voice == id) return;
    setState(() => voiceBusy = true);
    try {
      final found = await widget.api.chooseVoice(id);
      if (!mounted) return;
      setState(() {
        voices = found;
        voiceTrouble = null;
      });
    } on SignedOut {
      _signedOut();
    } catch (_) {
      if (mounted) {
        setState(
          () => voiceTrouble =
              "The app could not save Kevin's voice. "
              'Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => voiceBusy = false);
    }
  }

  /// Plays a short sentence in [id], so a person hears it before picking it.
  /// A voice Kevin uses for the first time can take a while.
  Future<void> _listen(String id) async {
    if (listening != null) return;
    final turn = ++_sample;
    setState(() => listening = id);
    try {
      final sound = await widget.api.say(
        'Hi, I am Kevin. This is how I sound.',
        voice: id,
      );
      if (turn != _sample || !mounted) return;
      final speaker = _speaker ??= VoiceScreen.device();
      await speaker.play(sound);
    } on SignedOut {
      _signedOut();
    } catch (_) {
      if (turn == _sample && mounted) {
        setState(
          () => voiceTrouble =
              'The app could not play that voice. '
              'Try again.',
        );
      }
    } finally {
      if (turn == _sample && mounted) setState(() => listening = null);
    }
  }

  @override
  void dispose() {
    _sample++;
    _speaker?.stopPlaying().catchError((_) {});
    _speaker?.dispose();
    _zip.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _signedOut() {
    if (mounted) widget.onSignedOut();
  }

  Future<void> _setAloud(bool on) async {
    setState(() => aloud = on);
    await Store.setAloud(on);
  }

  Future<void> _setQuietWhenTyped(bool on) async {
    setState(() => quietWhenTyped = on);
    await Store.setQuietWhenTyped(on);
  }

  Future<void> _setNudges(bool on) async {
    setState(() => nudgesOn = on);
    await setNudgesOn(widget.api, on);
  }

  Future<void> _setTheme(ThemeMode theme) async {
    looks.value = Looks(theme, looks.value.textScale);
    setState(() {});
    await Store.setLook(themeNames[theme]!);
  }

  Future<void> _setTextSize(String size) async {
    looks.value = Looks(looks.value.theme, textScales[size]!);
    setState(() {});
    await Store.setTextSize(size);
  }

  Future<void> _unmute(String word) async {
    if (unmuting != null) return;
    setState(() => unmuting = word);
    try {
      await widget.api.unmuteNudges(word);
      if (!mounted) return;
      setState(() {
        muted = [...?muted]..remove(word);
        mutedTrouble = null;
      });
    } on SignedOut {
      _signedOut();
    } catch (_) {
      if (mounted) {
        setState(
          () => mutedTrouble =
              'The app could not unmute '
              '"${_shown(word)}". '
              'Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => unmuting = null);
    }
  }

  Future<void> _signOut() async {
    if (signingOut) return;
    setState(() => signingOut = true);
    if (!await _mayLoseOtherChanges()) {
      if (mounted) setState(() => signingOut = false);
      return;
    }
    isSigningOut = true;
    try {
      await widget.api.logout();
      final stillSignedIn = await _otherApps?.signOutOthers() ?? const [];
      if (stillSignedIn.isNotEmpty) _tellStillSignedIn();
      // Also when the page closed while the server answered: the home screen
      // must still stop the nudges of this account.
      widget.onSignedOut();
    } finally {
      isSigningOut = false;
    }
  }

  /// The other Kevin apps on the phone. None for the demo, which has no login.
  SharedLogin? get _otherApps => widget.api is DemoApi ? null : sharedLogin;

  /// Asks first when signing out loses changes in the other Kevin apps.
  Future<bool> _mayLoseOtherChanges() async {
    final waitingCount = await _otherApps?.countOtherWaitingChanges() ?? 0;
    if (waitingCount == 0) return true;
    if (!mounted) return false;
    final changes = waitingCount == 1 ? 'A change' : '$waitingCount changes';
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: Text(
          'This also signs out the other Kevin apps on this phone. $changes '
          'in them not sent home yet will be lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    return yes ?? false;
  }

  void _tellStillSignedIn() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Another Kevin app did not answer. Open it to sign out there too.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: NarrowSafeArea(
        child: Column(
          children: [
            const Header('Settings'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  _pagesCard(),
                  _talkCard(),
                  _lookCard(),
                  _nudgesCard(),
                  if (remembers != null) _memoryCard(remembers!),
                  if (!ownersOnly) _placeCard(),
                  _partsCard(),
                  if (canHearWakeWord) _wakeWordCard(),
                  const OfflineModelCard(),
                  _voiceCard(),
                  _accountCard(),
                  _aboutCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Kevin's voice: the four house voices, each with a Listen button.
  Widget _voiceCard() {
    final now = voices;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title("Kevin's voice"),
          const SizedBox(height: 4),
          if (now == null && voiceTrouble == null)
            const LinearProgressIndicator(),
          if (now != null)
            RadioGroup<String>(
              groupValue: now.voice,
              onChanged: (id) {
                if (id != null && !voiceBusy) _chooseVoice(id);
              },
              child: Column(
                children: [for (final v in now.choices) _voiceRow(v)],
              ),
            ),
          if (voiceTrouble != null) Text(voiceTrouble!),
          if (voiceLoadFailed) _tryAgain(_loadVoices),
        ],
      ),
    );
  }

  /// One voice to pick, with a button to hear it first.
  Widget _voiceRow(KevinVoice v) => _onCard(
    RadioListTile<String>(
      contentPadding: EdgeInsets.zero,
      value: v.id,
      title: Text(v.name),
      secondary: IconButton(
        tooltip: 'Listen to ${v.name}',
        icon: Icon(
          listening == v.id ? Icons.hourglass_top : Icons.play_circle_outline,
        ),
        onPressed: listening == null ? () => _listen(v.id) : null,
      ),
    ),
  );

  /// Pages that are opened too rarely for a button on the home screen.
  Widget _pagesCard() => SoftCard(
    child: Column(
      children: [
        _pageRow(Icons.history, 'Diary', widget.onOpenDiary),
        // An older server has no memories to show.
        if (remembers != null)
          _pageRow(
            Icons.psychology_outlined,
            'What Kevin remembers',
            _openMemories,
          ),
      ],
    ),
  );

  Widget _pageRow(IconData icon, String title, VoidCallback? onTap) => _onCard(
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );

  void _openMemories() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MemoryScreen(api: widget.api, onSignedOut: _signedOut),
      ),
    );
  }

  Widget _talkCard() => SoftCard(
    child: _onCard(
      Column(
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Only speak when I talk'),
            subtitle: const Text(
              'When you type, Kevin answers without his voice.',
            ),
            value: quietWhenTyped,
            onChanged: _setQuietWhenTyped,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Read answers out loud'),
            subtitle: const Text(
              'Kevin also reads his answer to a typed '
              'message.',
            ),
            // The switch above overrules this one, so it shows as off.
            value: aloud && !quietWhenTyped,
            onChanged: quietWhenTyped ? null : _setAloud,
          ),
        ],
      ),
    ),
  );

  Widget _lookCard() {
    final now = looks.value;
    const themes = [ThemeMode.system, ThemeMode.light, ThemeMode.dark];
    const sizes = ['small', 'normal', 'large'];
    var sizeIndex = 1;
    for (var i = 0; i < sizes.length; i++) {
      if (textScales[sizes[i]] == now.textScale) sizeIndex = i;
    }
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('Light or dark'),
          Segments(
            const ['Like phone', 'Light', 'Dark'],
            index: themes.indexOf(now.theme),
            margin: _barSpace,
            onPick: (i) => _setTheme(themes[i]),
          ),
          _title('Text size'),
          Segments(
            const ['Small', 'Normal', 'Large'],
            index: sizeIndex,
            margin: _barSpace,
            onPick: (i) => _setTextSize(sizes[i]),
          ),
        ],
      ),
    );
  }

  Widget _nudgesCard() {
    final words = muted;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _onCard(
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Nudges and reminders'),
              subtitle: const Text(
                'On this phone: what you asked for, short nudges, and '
                'memories and tasks to check.',
              ),
              value: nudgesOn,
              onChanged: _setNudges,
            ),
          ),
          if (nudgesOn && !ringsOnTime)
            _onCard(
              const ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Reminders can ring a few minutes late'),
                subtitle: Text(
                  'Let Kevin set alarms on this phone, and they ring on '
                  'time.',
                ),
                trailing: TextButton(
                  onPressed: askToRingOnTime,
                  child: Text('Allow'),
                ),
              ),
            ),
          const SizedBox(height: 8),
          if (ownersOnly)
            const Text(
              "Muted words and quiet hours are for the owners' "
              'accounts.',
            ),
          if (!ownersOnly) ..._mutedPart(words),
          if (!ownersOnly) ...[const SizedBox(height: 14), ..._quietPart()],
        ],
      ),
    );
  }

  /// The switch for this app's part of Kevin's memory.
  Widget _memoryCard(bool on) => SoftCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _onCard(
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text("Kevin's memory"),
            subtitle: const Text(
              'Kevin asks if he should remember important things you write to '
              'him here, and reminds you of what your plans need. What you still '
              'have to do goes to your list in Kevin Tasks. "Remember '
              'this" works with it off.',
            ),
            value: on,
            onChanged: remembersBusy ? null : _setRemembers,
          ),
        ),
        if (remembersTrouble != null) Text(remembersTrouble!),
      ],
    ),
  );

  /// The muted words, and a tap to allow one again.
  List<Widget> _mutedPart(List<String>? words) {
    return [
      _title('Muted words'),
      const SizedBox(height: 4),
      if (words == null) const LinearProgressIndicator(),
      if (words != null && words.isEmpty && mutedTrouble == null)
        const Text(
          'No muted words. Tap "Mute" on a nudge to stop nudges '
          'about a word.',
        ),
      if (mutedTrouble != null) Text(mutedTrouble!),
      if (mutedLoadFailed) _tryAgain(_loadMuted),
      if (words != null && words.isNotEmpty)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final word in words)
              SoftChip(
                unmuting == word ? '${_shown(word)}...' : _shown(word),
                icon: Icons.notifications_off,
                onTap: () => _unmute(word),
              ),
          ],
        ),
      if (words != null && words.isNotEmpty) ...[
        const SizedBox(height: 6),
        const Text('Tap a word to allow its nudges again.'),
      ],
    ];
  }

  /// Quiet hours: when Kevin holds nudges and news until later.
  List<Widget> _quietPart() {
    final hours = quiet;
    return [
      _title('Quiet hours'),
      const SizedBox(height: 4),
      if (hours == null && quietTrouble == null)
        const LinearProgressIndicator(),
      if (hours != null) ...[
        Text(_quietWords(hours)),
        const SizedBox(height: 8),
        // A Wrap: at a big text size on a narrow phone, "To" goes below.
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            _labeled(
              'From',
              _hourPicker(
                hours.from,
                'Quiet from',
                (h) =>
                    _changeQuiet(() => widget.api.setQuietHours(h, hours.to)),
              ),
            ),
            _labeled(
              'To',
              _hourPicker(
                hours.to,
                'Quiet to',
                (h) =>
                    _changeQuiet(() => widget.api.setQuietHours(hours.from, h)),
              ),
            ),
          ],
        ),
        // Below the pickers: they stay where they are when the hours
        // become your own. At least a button's height; big text may wrap.
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            alignment: Alignment.centerLeft,
            child: hours.own
                ? TextButton(
                    onPressed: quietBusy
                        ? null
                        : () => _changeQuiet(widget.api.useHouseQuietHours),
                    child: const Text("Use the house's hours"),
                  )
                : const Text("These are the house's hours."),
          ),
        ),
      ],
      if (quietTrouble != null) Text(quietTrouble!),
      if (quietLoadFailed) _tryAgain(_loadQuiet),
    ];
  }

  /// A button that loads a part of the page again, after it failed.
  Widget _tryAgain(Future<void> Function() load) =>
      TextButton(onPressed: load, child: const Text('Try again'));

  /// A small label above a picker.
  Widget _labeled(String label, Widget picker) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [Text(label), picker],
  );

  Widget _hourPicker(int value, String label, ValueChanged<int> onPick) {
    return Semantics(
      label: label,
      child: DropdownButton<int>(
        value: value,
        onChanged: quietBusy
            ? null
            : (h) {
                if (h != null && h != value) onPick(h);
              },
        items: [
          for (var h = 0; h < 24; h++)
            DropdownMenuItem(value: h, child: Text(_clock(h))),
        ],
      ),
    );
  }

  /// The sentence about the hours. The same start and end means none.
  String _quietWords(QuietHours hours) {
    if (hours.from == hours.to) {
      return 'No quiet hours: Kevin may buzz your phone at any hour. Pick '
          'two different hours to set some.';
    }
    return 'Kevin does not buzz your phone from ${_clock(hours.from)} to '
        '${_clock(hours.to)}. What comes then waits until after.';
  }

  String _clock(int hour) =>
      phoneTime(context, TimeOfDay(hour: hour, minute: 0));

  /// Weather place: the house's, or this person's own ZIP code. It counts for
  /// the home screen's weather and for weather nudges.
  Widget _placeCard() {
    final now = place;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('Weather place'),
          const SizedBox(height: 4),
          if (now == null && placeTrouble == null)
            const LinearProgressIndicator(),
          if (now != null)
            Text(
              now.own
                  ? 'Your weather and weather nudges are for ZIP ${now.zip}.'
                  : "Your weather and weather nudges are for the house.",
            ),
          // Only once the place is known: a save before that could be
          // overwritten by the late answer of the first load.
          if (now != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  // Its own node: without it the box took the card's words, and
                  // a screen reader heard only the typed ZIP.
                  child: Semantics(
                    container: true,
                    child: TextField(
                      controller: _zip,
                      keyboardType: TextInputType.number,
                      maxLength: 5,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'ZIP code',
                        counterText: '',
                      ),
                      onSubmitted: (_) => _saveZip(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
                  onPressed: placeBusy ? null : _saveZip,
                  child: const Text('Save'),
                ),
              ],
            ),
            // Right under the box, so the open keyboard does not hide it.
            if (placeTrouble != null) _placeErrorLine(placeTrouble!),
            if (now.own)
              TextButton(
                onPressed: placeBusy
                    ? null
                    : () => _changePlace(widget.api.useHouseWeather),
                child: const Text("Use the house's weather"),
              ),
          ],
          if (now == null && placeTrouble != null)
            _placeErrorLine(placeTrouble!),
          if (placeLoadFailed) _tryAgain(_loadPlace),
        ],
      ),
    );
  }

  Widget _partsCard() {
    final now = phoneParts.value;
    return SoftCard(
      child: Column(
        children: [
          _onCard(
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Microphone'),
              subtitle: const Text(
                'Off: you type to Kevin. He never asks for '
                'the microphone.',
              ),
              value: now.mic,
              onChanged: _setMic,
            ),
          ),
          _onCard(
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Camera'),
              subtitle: const Text(
                'Off: no live camera and no new photos. You '
                'can still send a photo from the gallery.',
              ),
              value: now.camera,
              onChanged: _setCamera,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _setMic(bool on) async {
    phoneParts.value = PhoneParts(mic: on, camera: phoneParts.value.camera);
    setState(() {});
    if (!await Store.setMicOff(!on)) _notSaved();
    await WidgetTaps.setMic(on);
    // "Hey Kevin" may have been chosen while the microphone was off, so
    // Android was not asked for it yet. Choosing it again asks.
    if (on && wakeWordMode != WakeWordMode.off) {
      await _setWakeWordMode(wakeWordMode);
    }
  }

  Future<void> _setCamera(bool on) async {
    phoneParts.value = PhoneParts(mic: phoneParts.value.mic, camera: on);
    setState(() {});
    if (!await Store.setCameraOff(!on)) _notSaved();
  }

  /// "Hey Kevin": off, only on a charger or dock, or always.
  Widget _wakeWordCard() {
    const modes = [
      WakeWordMode.off,
      WakeWordMode.whileCharging,
      WakeWordMode.always,
    ];
    final isOn = wakeWordMode != WakeWordMode.off;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('Listen for "Hey Kevin"'),
          Segments(
            const ['Off', 'Charging', 'Always'],
            index: modes.indexOf(wakeWordMode),
            margin: _barSpace,
            onPick: (i) => _setWakeWordMode(modes[i]),
          ),
          Text(_wakeWordExplanation()),
          if (isOn && !phoneParts.value.mic) ...[
            const SizedBox(height: 8),
            const Text('Turn on the microphone above to use it.'),
          ],
          if (isOn && !isAssistant) ...[
            const SizedBox(height: 8),
            const Text(
              'Kevin is not listening yet. Choose him as the digital '
              'assistant app. If he is chosen already, restart this device.',
            ),
            TextButton(
              onPressed: _chooseAssistant,
              child: const Text('Choose the assistant'),
            ),
          ],
          if (isOn && phoneParts.value.mic && isAssistant) ...[
            const SizedBox(height: 8),
            const WakeWordTest(),
          ],
          if (wakeWordTrouble != null) Text(wakeWordTrouble!),
        ],
      ),
    );
  }

  String _wakeWordExplanation() => switch (wakeWordMode) {
    WakeWordMode.off => 'Kevin listens only after you tap or hold a button.',
    WakeWordMode.whileCharging =>
      'Kevin listens on a charger or a dock, also while locked. Unplug to '
          'stop him. The sound stays on this device until he hears his name.',
    WakeWordMode.always =>
      'Kevin always listens, also while locked. This uses more battery. The '
          'sound stays on this device until he hears his name.',
  };

  Future<void> _setWakeWordMode(WakeWordMode mode) async {
    setState(() => wakeWordTrouble = null);
    if (mode != WakeWordMode.off && !await _mayUseMicrophone()) {
      _showWakeWordTrouble(
        'Allow the microphone for Kevin in this device\'s settings first.',
      );
      return;
    }
    if (!await WakeWord.setMode(mode)) {
      _showWakeWordTrouble('The app could not save this choice. Try again.');
      return;
    }
    if (mounted) setState(() => wakeWordMode = mode);
  }

  /// Asks for the microphone when Android has no answer yet. With it off in
  /// Kevin's own settings the app must not ask, and the card says why.
  Future<bool> _mayUseMicrophone() async {
    if (!phoneParts.value.mic) return true;
    final microphone = _speaker ??= VoiceScreen.device();
    return microphone.allowed().catchError((_) => false);
  }

  Future<void> _chooseAssistant() async {
    if (await WakeWord.chooseAssistant()) return;
    _showWakeWordTrouble(
      'Open the settings of this device, and look for "Digital assistant '
      'app".',
    );
  }

  void _showWakeWordTrouble(String words) {
    if (mounted) setState(() => wakeWordTrouble = words);
  }

  /// The choice works until the app closes, but the phone did not keep it.
  void _notSaved() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'The phone could not save this choice. It works until '
          'Kevin closes.',
        ),
      ),
    );
  }

  Widget _accountCard() => SoftCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('Account'),
        const SizedBox(height: 4),
        Text(email == null ? 'Signed in' : 'Signed in as $email'),
        const SizedBox(height: 4),
        Text('Server: ${widget.api.base}'),
        const SizedBox(height: 4),
        const Text(
          'To use another server, sign out. Then change the '
          'server on the sign-in screen.',
        ),
        if (_otherApps != null) ...[
          const SizedBox(height: 4),
          const Text(
            'Sign out also signs out the other Kevin apps on this phone.',
          ),
        ],
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.logout),
          label: Text(signingOut ? 'Signing out...' : 'Sign out'),
          onPressed: signingOut ? null : _signOut,
        ),
      ],
    ),
  );

  Widget _aboutCard() =>
      SoftCard(child: Text('Kevin app version ${version ?? 'unknown'}'));

  /// A muted word as it shows. The model may have saved it with marks that
  /// turn text around; Unmute still sends the word exactly as the server has it.
  String _shown(String word) => withoutDirectionMarks(word).trim();

  /// A list row on a card: the card's colour shows through its own ink.
  Widget _onCard(Widget tile) =>
      Material(type: MaterialType.transparency, child: tile);

  Widget _title(String text) =>
      Text(text, style: Theme.of(context).textTheme.titleMedium);
}
