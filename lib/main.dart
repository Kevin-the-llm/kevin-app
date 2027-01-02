// Kevin: the app to talk to Kevin, the self-hosted household assistant.
//
// Screens, in the order a person meets them:
//   Setup  -> type the server address (only on the first start), or try
//             the demo with made-up data (demo_api.dart)
//   Login  -> email and password
//   Home   -> Kevin says hello and shows what waits for you (today.dart)
//   Chats  -> list of conversations
//   Chat   -> one conversation
//   Kevin watches -> errands and the diary (errands.dart)
//   Settings -> the choices, the account and Sign out (settings.dart)
// The colours and the shared parts are in look.dart.
// Kevin himself is drawn in kevin_avatar.dart.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';

import 'act_at_once.dart';
import 'api.dart';
import 'app_card_view.dart';
import 'brief_screen.dart';
import 'call_ask.dart';
import 'day_answer.dart';
import 'day_ask.dart';
import 'day_copy.dart';
import 'demo_api.dart';
import 'document.dart';
import 'document_chip.dart';
import 'errands.dart';
import 'home_ca.dart';
import 'home_chats.dart';
import 'kevin_avatar.dart';
import 'kevin_markdown.dart';
import 'music.dart';
import 'photo.dart';
import 'look.dart';
import 'nudges.dart';
import 'offline_chats.dart';
import 'offline_kevin.dart';
import 'offline_model.dart';
import 'quick_clock.dart';
import 'quick_phone.dart';
import 'picture.dart';
import 'proposal_card.dart';
import 'reminders.dart';
import 'report.dart';
import 'settings.dart';
import 'shared.dart';
import 'shared_login.dart';
import 'store.dart';
import 'today.dart';
import 'video.dart';
import 'voice.dart';
import 'place_card_view.dart';
import 'weather_card_view.dart';
import 'widget_taps.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.prepare();
  await loadHomeCa();
  await loadLooks();
  await loadPhoneParts();
  sharedLogin = SharedLogin();
  // The home screen widgets follow the app, also after a storage error.
  await WidgetTaps.setMic(phoneParts.value.mic);
  // The phone's assistant button opens the app at "/assist": only the small
  // panel over the app that is open, not the whole Kevin app.
  final panel =
      WidgetsBinding.instance.platformDispatcher.defaultRouteName == '/assist';
  runApp(panel ? const AssistApp() : const KevinApp());
}

/// Kevin as the phone's assistant: a panel that comes up over the open app.
class AssistApp extends StatefulWidget {
  const AssistApp({super.key});
  @override
  State<AssistApp> createState() => _AssistAppState();
}

class _AssistAppState extends State<AssistApp> {
  Api? api;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final saved = await savedApi();
    if (!mounted) return;
    setState(() {
      if (saved != null && saved.hasLogin) api = saved;
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Looks>(
    valueListenable: looks,
    builder: (context, now, _) => MaterialApp(
      title: 'Kevin',
      debugShowCheckedModeBanner: false,
      theme: KevinApp.theme(Brightness.light),
      darkTheme: KevinApp.theme(Brightness.dark),
      themeMode: now.theme,
      builder: withTextSize,
      // The window is see-through: the open app shows behind the panel.
      color: Colors.transparent,
      initialRoute: '/',
      home: loading
          ? const SizedBox.shrink()
          : VoiceScreen(
              api: api,
              panel: true,
              onSignedOut: () {
                ChatScreen.clearDrafts();
                setState(() => api = null);
              },
              onClose: () => SystemNavigator.pop(),
            ),
    ),
  );
}

class KevinApp extends StatelessWidget {
  const KevinApp({super.key});

  /// "Kevin's place": warm colours, heavy round letters, white cards.
  /// The text is a little larger than the default so a child or a
  /// grandparent can read it.
  static ThemeData theme(Brightness brightness) {
    final k = brightness == Brightness.light
        ? KevinColors.light
        : KevinColors.dark;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: k.coral,
          brightness: brightness,
        ).copyWith(
          primary: k.coral,
          onPrimary: Colors.white,
          surface: k.bg,
          onSurface: k.ink,
          onSurfaceVariant: k.soft,
        );
    final base = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      fontFamily: 'Nunito',
    );
    // Sizes are given one by one. `apply(fontSizeFactor:)` crashes here:
    // these styles get their size later, when the theme meets a language.
    TextStyle? w(TextStyle? s, double size, FontWeight weight) =>
        s?.copyWith(fontSize: size, fontWeight: weight);
    final t = base.textTheme;
    return base.copyWith(
      extensions: [k],
      scaffoldBackgroundColor: k.bg,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: k.ink,
        // Flutter guesses from the bar's colour, and a see-through bar counts
        // as dark: the phone's clock was white on cream.
        systemOverlayStyle: clockStyle(brightness),
      ),
      textTheme: t.copyWith(
        bodyLarge: w(t.bodyLarge, 17, FontWeight.w600),
        bodyMedium: w(t.bodyMedium, 15.5, FontWeight.w600),
        bodySmall: w(t.bodySmall, 13.5, FontWeight.w600),
        titleLarge: w(t.titleLarge, 21, FontWeight.w900),
        titleMedium: w(t.titleMedium, 17, FontWeight.w800),
        labelLarge: w(t.labelLarge, 15.5, FontWeight.w800),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          shape: const StadiumBorder(),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: k.card,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: k.edge, width: 2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: k.edge, width: 2),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Looks>(
    valueListenable: looks,
    builder: (context, now, _) => MaterialApp(
      title: 'Kevin',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: now.theme,
      builder: (context, page) => AnnotatedRegion<SystemUiOverlayStyle>(
        // The home screen sets a light clock at night. Without a colour of
        // their own, the cream screens on top of it would keep that.
        value: clockStyle(Theme.of(context).brightness),
        child: withTextSize(context, page),
      ),
      home: const Gate(),
    ),
  );

  /// Dark clock and icons on a light theme, light ones on a dark theme.
  static SystemUiOverlayStyle clockStyle(Brightness theme) =>
      theme == Brightness.light
      ? SystemUiOverlayStyle.dark
      : SystemUiOverlayStyle.light;
}

/// Decides which screen comes first.
class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  Api? api;
  bool loading = true;

  /// True while the person can see the app.
  bool _isVisible = false;

  /// True while the other Kevin apps are asked for a login.
  bool _isLooking = false;

  /// True from a start without a login until the other apps answered for the
  /// first time. The setup screen would only flash by.
  bool _isFirstLook = false;

  /// What the setup and sign-in screens say about the other Kevin apps.
  String? _notice;

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: _changeVisibility);
    _load();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final saved = await savedApi();
    if (!mounted) return;
    setState(() {
      api = saved;
      _isFirstLook = sharedLogin != null && !_hasLogin;
      loading = false;
    });
    final lender = KevinLender().answering(signOut: _signOutForOtherApp);
    unawaited(sharedLogin?.startLending(lender));
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null) _changeVisibility(state);
    _lookForLogin();
  }

  void _changeVisibility(AppLifecycleState state) {
    final wasVisible = _isVisible;
    _isVisible =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (_isVisible && !wasVisible) {
      _lookForLogin();
      final listening = _listening;
      if (listening != null) {
        unawaited(refreshReminders(listening));
        unawaited(refreshDayCopy(listening));
      }
    }
  }

  /// True in the demo too: it must not turn into somebody's real chats.
  bool get _hasLogin => api?.hasLogin ?? false;

  /// Opens Kevin with the login of another Kevin app, if there is one. Only
  /// while the person looks at the app: after a sign-out of all the apps, one
  /// in the background must not find a login that is about to end.
  Future<void> _lookForLogin() async {
    final otherApps = sharedLogin;
    if (otherApps == null || loading || _hasLogin) return;
    if (!_isVisible || isSigningOut || _isLooking) return;
    _isLooking = true;
    var result = BorrowResult.nothing;
    Api? saved;
    try {
      result = await borrowLogin(otherApps);
      if (result == BorrowResult.borrowed) saved = await savedApi();
    } on PlatformException {
      // The phone's storage did not answer: the person can still sign in.
    } finally {
      _isLooking = false;
    }
    if (!mounted) return;
    setState(() {
      _isFirstLook = false;
      _notice = result == BorrowResult.notHome ? _notHomeNotice : null;
      // The person may have signed in, or opened the demo, meanwhile.
      if (saved != null && !_hasLogin) api = saved;
    });
  }

  static const _notHomeNotice =
      "You are signed in to another Kevin app, but Kevin can't be reached. "
      'Are you at home or on the VPN?';

  /// Another Kevin app signs out all of them.
  Future<void> _signOutForOtherApp() async {
    final signedInApi = api;
    if (signedInApi == null || !signedInApi.hasLogin) return;
    if (signedInApi is DemoApi) return;
    isSigningOut = true;
    try {
      await signedInApi.logout();
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      _signedOut();
    } finally {
      isSigningOut = false;
    }
  }

  Api? _listening;

  void _signedOut() {
    _listening = null;
    ChatScreen.clearDrafts();
    forgetOfflineChats().ignore();
    forgetDayCopy().ignore();
    stopNudges();
    // A load that still ran when the app closed can get here late.
    if (!mounted) return;
    setState(() {
      // Signing out of the demo goes back to the server address.
      if (api is DemoApi) api = null;
    });
    // The login ran out. Another Kevin app may have a newer one.
    _lookForLogin();
  }

  /// Opens Kevin with made-up data. Nothing is saved, so the next start
  /// shows the server address screen again.
  void _startDemo() {
    setState(() => api = DemoApi());
  }

  @override
  Widget build(BuildContext context) {
    if (loading || _isFirstLook) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final a = api;
    if (a == null) {
      return SetupScreen(
        onDone: (server) async {
          await Store.setServer(server);
          setState(() => api = apiWithStore(server));
        },
        onDemo: _startDemo,
        notice: _notice,
      );
    }
    if (!a.hasLogin) {
      return LoginScreen(
        api: a,
        onDone: () => setState(() {}),
        onChangeServer: () => setState(() => api = null),
        notice: _notice,
      );
    }
    if (!identical(_listening, a)) {
      _listening = a;
      startNudges(a); // listens for this person's nudges
    }
    return HomeScreen(api: a, onSignedOut: _signedOut);
  }
}

// --- Setup -------------------------------------------------------------------

class SetupScreen extends StatefulWidget {
  const SetupScreen({
    super.key,
    required this.onDone,
    required this.onDemo,
    this.notice,
  });
  final Future<void> Function(String server) onDone;

  /// Opens the demo, for people with no Kevin server yet.
  final VoidCallback onDemo;

  /// What to say about the other Kevin apps on the phone.
  final String? notice;
  @override
  State<SetupScreen> createState() => _SetupState();
}

class _SetupState extends State<SetupScreen> {
  final _c = TextEditingController(text: 'https://');
  String? error;
  bool busy = false;

  Future<void> _go() async {
    final server = cleanServerAddress(_c.text);
    if (server == null) {
      setState(() => error = 'Type the address of your Kevin server.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final homeCa = await homeCaFor(server, confirm: _askToTrust);
      await saveHomeCa(homeCa?.pem);
      if (!await Api(server).reachable()) throw 'no answer';
      await widget.onDone(server);
    } on NoTrustedCa {
      setState(
        () => error =
            "The app does not trust this server's certificate. If it is "
            "your household's own, add its certificate authority in the "
            "phone's settings, then try again.",
      );
    } catch (_) {
      setState(
        () => error =
            'The app cannot reach that address. '
            'Check the address and the network.',
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Asks once before the app trusts the household's own [ca].
  Future<bool> _askToTrust(PhoneCa ca) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Trust this certificate?'),
        content: Text(
          "This server's certificate comes from ${ca.name}, a certificate "
          'authority someone added to this phone. Trust it for Kevin only '
          'if it is your own.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('No'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Trust'),
          ),
        ],
      ),
    );
    return yes ?? false;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Kevin')),
    body: NarrowScroll(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: KevinAvatar(size: 140, move: KevinMove.wave)),
          const SizedBox(height: 8),
          if (widget.notice != null) ...[
            Text(widget.notice!),
            const SizedBox(height: 16),
          ],
          const Text(
            'Server address',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Type the address of your Kevin chat, for example '
            'https://kevin.example.com.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _c,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(errorText: error, errorMaxLines: 3),
            onSubmitted: (_) => _go(),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy ? null : _go,
            child: Text(busy ? 'Checking...' : 'Continue'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: busy ? null : widget.onDemo,
            child: const Text('No server yet? Try the demo'),
          ),
        ],
      ),
    ),
  );
}

// --- Login -------------------------------------------------------------------

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.api,
    required this.onDone,
    required this.onChangeServer,
    this.notice,
  });
  final Api api;
  final VoidCallback onDone;
  final VoidCallback onChangeServer;

  /// What to say about the other Kevin apps on the phone.
  final String? notice;
  @override
  State<LoginScreen> createState() => _LoginState();
}

class _LoginState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? error;
  bool busy = false;

  Future<void> _go() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => error = 'Type your email and password.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.login(_email.text, _password.text);
      if (!widget.api.hasLogin) throw ApiError(0, 'The server sent no login.');
      widget.onDone();
    } on ApiError catch (e) {
      setState(() => error = e.message);
    } catch (_) {
      setState(() => error = 'The app cannot reach the server.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sign in')),
    body: NarrowScroll(
      padding: const EdgeInsets.all(24),
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: KevinAvatar(size: 120)),
            const SizedBox(height: 12),
            if (widget.notice != null) ...[
              Text(widget.notice!),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              autofillHints: const [AutofillHints.username],
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: 'Password',
                errorText: error,
              ),
              onSubmitted: (_) => _go(),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy ? null : _go,
              child: Text(busy ? 'Signing in...' : 'Sign in'),
            ),
            TextButton(
              onPressed: widget.onChangeServer,
              child: Text('Server: ${widget.api.base}'),
            ),
          ],
        ),
      ),
    ),
  );
}

// --- Home -------------------------------------------------------------------

/// Kevin's place (today.dart), and the doors to the other screens.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.api, required this.onSignedOut});
  final Api api;
  final VoidCallback onSignedOut;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Api get api => widget.api;

  // A screen on top of the home screen must go away before the sign-in
  // screen can show.
  void out() {
    // A late answer after the sign-in screen already took its place.
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    widget.onSignedOut();
  }

  Future<void> open(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  Future<void> ask({SharedContent? shared}) => open(
    ChatScreen(api: api, conversation: null, shared: shared, onSignedOut: out),
  );

  @override
  void initState() {
    super.initState();
    // "Type" on a home screen widget: a new chat, on top of the home screen
    // only, so Back comes home.
    WidgetTaps.listen(() {
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      ask();
    });
    // The same for the Share menu of another app.
    ShareMenu.listen((shared) {
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      ask(shared: shared);
    });
  }

  @override
  void dispose() {
    WidgetTaps.stop();
    ShareMenu.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onSignedOut = widget.onSignedOut;
    Future<void> watch(bool diary) => open(
      WatchScreen(api: api, onSignedOut: out, diary: diary, onAsk: () => ask()),
    );

    return TodayScreen(
      api: api,
      onSignedOut: onSignedOut,
      onAsk: ask,
      onOpenChats: () => open(ChatsScreen(api: api, onSignedOut: out)),
      onOpenErrands: () => watch(false),
      onOpenBrief: () => open(BriefScreen(api: api, onSignedOut: out)),
      onOpenSettings: () => open(
        SettingsScreen(
          api: api,
          onSignedOut: out,
          onOpenDiary: () => watch(true),
        ),
      ),
      onTalk: () => open(VoiceScreen(api: api, onSignedOut: out)),
    );
  }
}

// --- Chats -------------------------------------------------------------------

class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.api, required this.onSignedOut});
  final Api api;
  final VoidCallback onSignedOut;
  @override
  State<ChatsScreen> createState() => _ChatsState();
}

class _ChatsState extends State<ChatsScreen> {
  List<Conversation>? chats;
  String? error;

  /// The chats with offline Kevin. Their tab shows only when there are some.
  List<OfflineChat> offline = const [];

  /// 0 = the normal chats, 1 = "Home": chats that only switched things,
  /// 2 = "Offline".
  int tab = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _loadOffline() async {
    try {
      final list = await offlineChats();
      if (mounted) setState(() => offline = list);
    } catch (_) {
      // The phone's storage did not answer. The other tabs still work.
    }
  }

  Future<void> _load() async {
    unawaited(_loadOffline());
    if (tab == 2) return;
    try {
      final list = await widget.api.conversations(archived: tab == 1);
      if (mounted) {
        setState(() {
          chats = list;
          error = null;
        });
      }
    } on SignedOut {
      widget.onSignedOut();
    } catch (e) {
      if (mounted) setState(() => error = 'The app cannot reach the server.');
    }
  }

  Future<void> _open(Conversation? c, {OfflineChat? offlineChat}) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          api: widget.api,
          conversation: c,
          offlineChat: offlineChat,
          onSignedOut: widget.onSignedOut,
        ),
      ),
    );
    _load();
  }

  Widget _row(String title, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    child: SoftCard(
      margin: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          const KevinAvatar(size: 36, head: true, still: true),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          Icon(Icons.chevron_right, color: KevinColors.of(context).soft),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: NarrowSafeArea(
        child: Column(
          children: [
            const Header('Chats'),
            Segments(
              ['Chats', 'Home', if (offline.isNotEmpty) 'Offline'],
              index: tab,
              onPick: (i) {
                if (i == tab) return;
                setState(() {
                  tab = i;
                  chats = null;
                  error = null;
                });
                _load();
              },
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: tab == 2
                    ? ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        children: [
                          for (final chat in offline)
                            _row(
                              chat.title,
                              () => _open(null, offlineChat: chat),
                            ),
                        ],
                      )
                    : error != null
                    ? ListView(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(error!),
                          ),
                        ],
                      )
                    : chats == null
                    ? const Center(child: CircularProgressIndicator())
                    : chats!.isEmpty
                    ? ListView(
                        children: [
                          const SizedBox(height: 24),
                          const Center(child: KevinAvatar(size: 140)),
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              tab == 1
                                  ? 'No home chats yet. A chat that '
                                        'only switches things, like '
                                        '"turn on the lights", goes here.'
                                  : 'No chats yet. Tap "New chat".',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        itemCount: chats!.length,
                        itemBuilder: (_, i) =>
                            _row(chats![i].title, () => _open(chats![i])),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
              child: AskBar(
                'New chat',
                icon: Icons.add,
                onTap: () => _open(null),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Chat --------------------------------------------------------------------

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.api,
    required this.conversation,
    this.offlineChat,
    this.shared,
    required this.onSignedOut,
  });
  final Api api;
  final Conversation? conversation;

  /// What another app shared, ready to send in this new chat.
  final SharedContent? shared;

  /// A chat with offline Kevin to go on with. The server does not know it, so
  /// there is no [conversation] then.
  final OfflineChat? offlineChat;
  final VoidCallback onSignedOut;

  /// While Kevin works: how often the app asks the server, and how long it
  /// goes on without any answer before it says so. Tests make them short.
  static Duration askEvery = const Duration(seconds: 2);

  /// Words typed but not sent, for each chat ('' is a new chat), while the
  /// app runs: leaving a chat does not lose them.
  static final drafts = <String, String>{};

  /// Counts sign-outs: a chat open during one keeps no draft when it closes.
  static int signOuts = 0;

  /// Forget every draft: the next person on this phone must not see them.
  static void clearDrafts() {
    drafts.clear();
    signOuts++;
  }

  static Duration patience = const Duration(minutes: 2);

  /// How long the server may take to say that it is there, before offline
  /// Kevin answers instead.
  static const serverPatience = Duration(seconds: 5);

  @override
  State<ChatScreen> createState() => _ChatState();
}

class _ChatState extends State<ChatScreen> with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  List<Message> messages = [];
  String? conversationId;
  String? pending; // the user's text while the server works on the reply
  String? error;
  bool loading = false;
  bool waiting = false; // the server still works on Kevin's reply

  /// What offline Kevin said in this chat.
  late List<OfflineTurn> _offlineTurns = widget.offlineChat?.turns ?? const [];

  /// True when offline Kevin is on. Looked up before the first message, so a
  /// phone without him sends as fast as ever.
  bool _hasOfflineKevin = false;

  /// The words of offline Kevin's answer so far. Null while he writes none.
  String? _offlineWords;

  /// Photos the person took or picked, to go with the next message.
  List<Photo> photos = [];
  List<Photo> _sendingPhotos = const []; // with the message on its way

  /// Files to go with the next message, and with the one on its way.
  List<Document> documents = [];
  List<Document> _sendingDocuments = const [];

  /// Which part of a long file Kevin did not read, in words for the person.
  String? _unreadPart;

  bool get _hasAttachments => photos.isNotEmpty || documents.isNotEmpty;

  /// Kevin reads his answers to typed messages out loud (settings.dart).
  bool aloud = false;
  VoiceDevice? _speaker;
  int _spoken = 0; // goes up to stop an answer that is being read

  /// The chat is in the "Home" list (home_chats.dart).
  late bool _archived = widget.conversation?.archived ?? false;

  /// True when the person is in the box to type, or there are words in it.
  /// Then the round button is "send"; else it is a microphone that starts
  /// a talk.
  bool typing = false;

  void _lookAtBox() {
    final now =
        _focus.hasFocus || _input.text.trim().isNotEmpty || _hasAttachments;
    if (now != typing && mounted) setState(() => typing = now);
  }

  /// When the server last answered "still working", or when the app came
  /// back to the front. The wait gives up only after a long time without an
  /// answer while the app is in front.
  DateTime _heard = DateTime.now();

  @override
  void initState() {
    super.initState();
    Store.chatReadsAloud().then((v) {
      if (mounted && v != aloud) setState(() => aloud = v);
    });
    WidgetsBinding.instance.addObserver(this);
    conversationId = widget.conversation?.id;
    _input.text = ChatScreen.drafts[conversationId ?? ''] ?? '';
    final shared = widget.shared;
    if (shared != null) {
      // Under the draft, if there is one: it must not get lost.
      _input.text = '${_input.text}\n${shared.text}'.trim();
      _attach(shared.files);
    }
    // A draft is already in the box: the button must be "send" at once.
    typing = _input.text.trim().isNotEmpty || _hasAttachments;
    _signOutsAtOpen = ChatScreen.signOuts;
    _input.addListener(_lookAtBox);
    _focus.addListener(_lookAtBox);
    messages = withOfflineTurns(const [], _offlineTurns);
    _lookForOfflineKevin();
    if (conversationId != null) _open();
  }

  @override
  void dispose() {
    if (_offlineWords != null) OfflineModel.cancelAnswer().ignore();
    WidgetsBinding.instance.removeObserver(this);
    _keepDraft();
    _focus.dispose();
    _spoken++;
    _speaker?.stopPlaying().catchError((_) {});
    _speaker?.dispose();
    super.dispose();
  }

  void _quiet() {
    _spoken++;
    _speaker?.stopPlaying().catchError((_) {});
  }

  /// Reads [text] out loud, one sentence after the other, like a talk does.
  /// False when the person stopped it.
  Future<bool> _readAloud(String text) async {
    final turn = ++_spoken;
    final parts = sentences(text);
    if (parts.isEmpty) return true;
    final speaker = _speaker ??= VoiceScreen.device();
    try {
      Future<Uint8List>? next = widget.api.say(parts[0]);
      for (var i = 0; i < parts.length && next != null; i++) {
        final sound = await next;
        next = i + 1 < parts.length ? widget.api.say(parts[i + 1]) : null;
        next?.ignore();
        if (turn != _spoken || !mounted) return false;
        await speaker.play(sound);
        if (turn != _spoken || !mounted) return false;
      }
    } catch (_) {
      if (turn == _spoken && mounted) {
        // A timer that was not set matters more, so its words stay.
        setState(
          () => error ??=
              'I could not play the sound. '
              'My answer is on the screen.',
        );
      }
    }
    return turn == _spoken;
  }

  /// What comes after a new answer: its steps for the clock and the phone's
  /// settings, read it out loud, then the music.
  Future<void> _afterAnswer(Message last) async {
    final problem = await runStepsBeforeSpeech(last.music);
    if (problem != null && mounted) setState(() => error = problem);
    // The answer says that it is done, so the problem is read in its place.
    if (aloud && mounted) {
      final isHeard = await _readAloud(problem ?? last.text);
      if (!isHeard && last.music.any((step) => step.calls)) return;
    }
    if (last.music.isNotEmpty && mounted) {
      final no = await runStepsAfterSpeech(last.music);
      if (no != null && mounted) setState(() => error = no);
    }
  }

  /// The answer can have set, moved or cancelled a reminder. When a new one
  /// can ring late, says so, with the way to change that.
  Future<void> _refreshReminders() async {
    final canBeLate = await refreshReminders(widget.api);
    if (!canBeLate || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Your reminder can ring a few minutes late.'),
        action: SnackBarAction(label: 'Fix', onPressed: askToRingOnTime),
      ),
    );
  }

  /// Puts the chat in the list it belongs in (home_chats.dart).
  Future<void> _sort() async {
    final id = conversationId;
    if (id == null || messages.isEmpty) return;
    _archived = await sortChat(widget.api, id, messages, archived: _archived);
  }

  /// Back from another app (or the phone was locked). The connection may
  /// have been cut, and the reply may have finished in the meantime.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _heard = DateTime.now();
    _lookForOfflineKevin();
    if (!waiting && conversationId != null) _open(quiet: true);
  }

  /// Show the chat. When Kevin still works on a reply (a video takes a
  /// minute), show him thinking and wait for it.
  Future<void> _open({bool quiet = false}) async {
    _checkingReply = true;
    try {
      await _reload(first: !quiet, quiet: quiet);
      await _waitForOpenReply();
    } finally {
      if (mounted) setState(() => _checkingReply = false);
    }
  }

  /// True until the server said if Kevin still writes the last answer.
  bool _checkingReply = false;

  Future<void> _waitForOpenReply() async {
    final id = conversationId;
    if (!mounted || id == null || waiting || pending != null) return;
    try {
      if (await widget.api.replying(id)) await _waitFor(id);
    } on SignedOut {
      _leave();
    } catch (_) {
      // Nothing to wait for that we know of; the chat is shown.
    }
  }

  /// Keep the words in the box for the next time this chat opens.
  int _signOutsAtOpen = 0;

  void _keepDraft() {
    if (ChatScreen.signOuts != _signOutsAtOpen) return;
    // A new chat that got an id: its draft now lives under that id.
    if (widget.conversation == null) ChatScreen.drafts.remove('');
    final key = conversationId ?? '';
    final words = _input.text;
    if (words.trim().isEmpty) {
      ChatScreen.drafts.remove(key);
    } else {
      ChatScreen.drafts[key] = words;
    }
  }

  /// The Send button: sends words or photos. With an empty box it puts the
  /// cursor in the box instead. It looks at the box when it is tapped.
  void _sendOrType() {
    if (_input.text.trim().isNotEmpty || _hasAttachments) {
      _send();
      return;
    }
    _startTyping();
  }

  /// Puts the cursor in the box with the keyboard up. After Back hid the
  /// keyboard the box keeps its focus, so only asking for focus is not enough.
  void _startTyping() {
    if (_focus.hasFocus) {
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
      return;
    }
    _focus.requestFocus();
  }

  /// Ask until the server has finished the reply in [id], then show it.
  /// A broken connection does not end the wait: a phone cuts it when the
  /// app goes to the background. Only [patience] without any answer, while
  /// the app is in front, does. 15 minutes at most: a video swaps models on
  /// the graphics card and can take a while.
  Future<void> _waitFor(String id) async {
    setState(() {
      waiting = true;
      error = null;
    });
    _heard = DateTime.now();
    final end = DateTime.now().add(const Duration(minutes: 15));
    try {
      while (DateTime.now().isBefore(end)) {
        await Future<void>.delayed(ChatScreen.askEvery);
        if (!mounted) return;
        try {
          if (!await widget.api.replying(id)) break;
          _heard = DateTime.now();
        } on ApiError {
          rethrow;
        } catch (_) {
          if (DateTime.now().difference(_heard) > ChatScreen.patience) rethrow;
        }
      }
      await _reload();
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  /// Read the chat from the server. [quiet]: a failure leaves the screen
  /// as it is (the app just came back to the front, and will try again).
  Future<void> _reload({bool first = false, bool quiet = false}) async {
    if (first) setState(() => loading = true);
    try {
      var list = await widget.api.messages(conversationId!);
      // The server can say "finished" a moment before it has saved the
      // reply's text. An empty last reply is read again, a few times.
      for (var i = 0; i < 3 && _looksUnsaved(list); i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!mounted) return;
        list = await widget.api.messages(conversationId!);
      }
      if (!mounted) return;
      setState(() {
        // Unsaved quick asks came before what the server has (a new chat),
        // so they stay on top instead of going away.
        messages = withOfflineTurns([..._unsaved, ...list], _offlineTurns);
        loading = false;
        error = null;
      });
      _toEnd();
    } on SignedOut {
      _leave();
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          if (!quiet) error = 'The app cannot reach the server.';
        });
      }
    }
  }

  static bool _looksUnsaved(List<Message> list) =>
      list.isNotEmpty &&
      !list.last.fromUser &&
      !list.last.failed &&
      list.last.text.isEmpty &&
      list.last.pictures.isEmpty;

  void _leave() {
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    widget.onSignedOut();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      // The list is built from the bottom up: its end is at 0.
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  });

  /// Takes a photo ([camera]) or picks some, for the next message. They go
  /// with the photos already there, up to [maxPhotos].
  Future<void> _getPhoto({required bool camera}) async {
    if (pending != null || waiting) return;
    try {
      final got = await getPhotos(camera: camera);
      if (got.isNotEmpty && mounted) {
        setState(() => _attach(PickedFiles(photos: got)));
      }
    } on PhotoProblem catch (e) {
      if (mounted) setState(() => error = e.message);
    }
    _lookAtBox();
  }

  /// Picks files for the next message.
  Future<void> _getFiles() async {
    if (pending != null || waiting) return;
    final picked = await pickFiles();
    if (!mounted) return;
    setState(() => _attach(picked));
    _lookAtBox();
  }

  /// Puts photos and files with the next message, up to [maxPhotos] together,
  /// and says which ones can't go.
  void _attach(PickedFiles picked) {
    final problems = [...picked.problems];
    final room = maxPhotos - photos.length - documents.length;
    final addedPhotos = picked.photos.take(room).toList();
    final addedDocuments = picked.documents.take(room - addedPhotos.length);
    photos = [...photos, ...addedPhotos];
    documents = [...documents, ...addedDocuments];
    if (picked.photos.length + picked.documents.length > room) {
      problems.add('Up to $maxPhotos photos or files go with one message.');
    }
    if (problems.isNotEmpty) error = problems.join('\n');
  }

  /// What Kevin is asked when the person sends photos or files with no words.
  String _askAboutAttachments() {
    if (documents.length == 1 && photos.isEmpty) return 'What is in this file?';
    if (documents.isNotEmpty) return 'What is in these files?';
    if (photos.length == 1) return 'What do you see in this picture?';
    return 'What do you see in these pictures?';
  }

  /// Puts photos and files on the server. Returns what the message needs.
  Future<List<Map<String, dynamic>>> _upload(
    List<Photo> sentPhotos,
    List<Document> sentDocuments,
  ) async {
    final files = <Map<String, dynamic>>[];
    for (final photo in sentPhotos) {
      files.add(await widget.api.sendPhoto(photo));
    }
    final notes = <String>[];
    final lengths = <String, int>{};
    for (final document in sentDocuments) {
      try {
        final sent = await widget.api.sendDocument(document);
        files.add(sent.file);
        lengths[document.name] = sent.textLength;
      } on NoWordsInDocument {
        final room = maxPhotos - sentPhotos.length - sentDocuments.length + 1;
        files.addAll(await _uploadScan(document, room, notes));
      }
    }
    notes.addAll(await _longFiles(lengths));
    if (notes.isNotEmpty) _unreadPart = notes.join('\n');
    return files;
  }

  /// Sends a PDF with no words in it, like a scan, as photos of its pages.
  Future<List<Map<String, dynamic>>> _uploadScan(
    Document document,
    int room,
    List<String> notes,
  ) async {
    final pages = document.isPdf ? await pdfPages(document, most: room) : null;
    if (pages == null) throw NoWordsInDocument(document.name);
    final shown = pages.photos.length;
    if (pages.pageCount > shown) {
      notes.add(
        'Kevin sees only the first $shown of the ${pages.pageCount} pages '
        'of ${document.name}.',
      );
    }
    return [for (final page in pages.photos) await widget.api.sendPhoto(page)];
  }

  /// A note for each file that may be too long for Kevin to read to the end.
  /// [lengths]: the letters in each file, by its name.
  Future<List<String>> _longFiles(Map<String, int> lengths) async {
    if (lengths.isEmpty) return const [];
    final tokens = await widget.api.documentTokens(
      conversationId,
      newDocuments: lengths.length,
    );
    // A piece has about 4 letters, but fewer in a table of numbers.
    final surelyRead = tokens * 3;
    return [
      for (final MapEntry(key: name, value: length) in lengths.entries)
        if (length > surelyRead)
          '$name is long, so Kevin may read only the first part.',
    ];
  }

  Future<void> _send() async {
    final typed = _input.text;
    var text = typed.trim();
    final sent = photos;
    final sentDocuments = documents;
    final onlyWords = !_hasAttachments;
    if ((text.isEmpty && onlyWords) || pending != null || waiting) return;
    if (text.isEmpty) text = _askAboutAttachments();
    if (onlyWords) text = askAboutLinkAlone(text);
    _input.clear();
    setState(() {
      pending = text;
      _sendingPhotos = sent;
      _sendingDocuments = sentDocuments;
      photos = [];
      documents = [];
      _unreadPart = null;
      error = null;
    });
    _toEnd();
    final before = messages.isEmpty ? null : messages.last.id;
    _quiet();
    var reachedServer = false;
    try {
      if (onlyWords && _hasOfflineKevin && await _isOutOfReach()) {
        if (await _usePhoneOffline(text)) return;
        if (await _showDayOffline(text)) return;
        await _answerOffline(text);
        return;
      }
      // The weather or the house: about a second, without the model.
      if (onlyWords && await _quick(text)) return;
      // All the photos go with the one message, in the order picked.
      final files = onlyWords ? null : await _upload(sent, sentDocuments);
      final id = await widget.api.send(
        text,
        conversationId: conversationId,
        // Never an unsaved quick answer: the server does not know it.
        parentMessageId: _parentId,
        // An answer that is read out loud is short and has no lists.
        spoken: aloud,
        files: files,
      );
      reachedServer = true;
      conversationId = id;
      await _waitFor(id);
      unawaited(_refreshReminders());
      // Read out loud and music only for the answer that came in just now.
      final last = messages.isEmpty ? null : messages.last;
      if (last != null && !last.fromUser && last.id != before) {
        unawaited(tellKevinTasks(last.tools));
        // Only here: opening an old chat must never act.
        unawaited(actAtOnce(widget.api, last.proposals));
        unawaited(_afterAnswer(last));
      }
      unawaited(_sort());
    } on SignedOut {
      _leave();
    } on ApiError catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'The app cannot reach the server.');
    } finally {
      if (mounted) {
        final keepForOneMoreTry = error != null && !reachedServer;
        setState(() {
          if (keepForOneMoreTry && !_hasAttachments) {
            photos = sent;
            documents = sentDocuments;
          }
          pending = null;
          _sendingPhotos = const [];
          _sendingDocuments = const [];
        });
        if (keepForOneMoreTry) _putBack(typed);
      }
    }
  }

  Future<void> _lookForOfflineKevin() async {
    final model = await OfflineModel.status();
    _hasOfflineKevin = model.state == OfflineModelState.ready;
    if (_hasOfflineKevin) unawaited(refreshDayCopy(widget.api));
  }

  /// True when home can't be reached. It is asked before a message goes out,
  /// so no message gets two answers.
  Future<bool> _isOutOfReach() async {
    try {
      final isThere = await widget.api.reachable().timeout(
        ChatScreen.serverPatience,
      );
      return !isThere;
    } catch (_) {
      return true;
    }
  }

  /// Does what [ask] wants from the clock app or the phone's settings, without
  /// the model. False when it is about something else.
  Future<bool> _usePhoneOffline(String ask) async {
    final answer = quickClock(ask) ?? quickPhone(ask) ?? await callAnswer(ask);
    if (answer == null) return false;
    final askedAt = DateTime.now();
    final problem = await runMusicSteps(answer.steps);
    if (!mounted) return true;
    await _keepOfflineTurn(
      OfflineTurn(
        question: ask,
        answer: problem ?? answer.text,
        askedAt: askedAt,
        afterId: _lastSavedId,
      ),
    );
    return true;
  }

  /// Answers a question about the calendar, tasks or reminders from the copy
  /// on this phone. False when [question] is about something else.
  Future<bool> _showDayOffline(String question) async {
    final askedAt = DateTime.now();
    final ask = readDayAsk(question, askedAt);
    if (ask == null) return false;
    final copy = await savedDayCopy();
    if (!mounted) return true;
    await _keepOfflineTurn(
      OfflineTurn(
        question: question,
        answer: dayAnswer(context, ask, copy, askedAt),
        askedAt: askedAt,
        afterId: _lastSavedId,
        isAboutDay: true,
      ),
    );
    return true;
  }

  /// The chat without the answers about the day, which the model must not
  /// retell.
  List<Message> get _messagesForModel {
    final hiddenIds = <String>{};
    for (final turn in _offlineTurns) {
      if (!turn.isAboutDay) continue;
      hiddenIds.addAll([for (final message in turn.messages) message.id]);
    }
    return [
      for (final message in messages)
        if (!hiddenIds.contains(message.id)) message,
    ];
  }

  /// Lets the model on the phone answer [question], and keeps both on the
  /// phone.
  Future<void> _answerOffline(String question) async {
    if (!mounted) return;
    final askedAt = DateTime.now();
    final words = StringBuffer();
    setState(() => _offlineWords = '');
    try {
      final isWhole = await OfflineModel.answer(
        instruction: offlineInstruction(askedAt),
        history: offlineHistory(_messagesForModel),
        question: question,
        onPiece: (piece) {
          words.write(piece);
          if (mounted) setState(() => _offlineWords = '$words');
        },
      );
      if (!mounted) return;
      final answer = '$words'.trim();
      if (!isWhole || answer.isEmpty) {
        setState(() => error = 'Offline Kevin could not answer. Try again.');
        return;
      }
      await _keepOfflineTurn(
        OfflineTurn(
          question: question,
          answer: answer,
          askedAt: askedAt,
          afterId: _lastSavedId,
        ),
      );
    } finally {
      if (mounted) setState(() => _offlineWords = null);
    }
  }

  /// Shows [turn] in the chat, and saves it unless the person signed out.
  Future<void> _keepOfflineTurn(OfflineTurn turn) async {
    setState(() {
      _offlineTurns = [..._offlineTurns, turn];
      messages = [...messages, ...turn.messages];
      pending = null;
      _offlineWords = null;
    });
    _toEnd();
    if (ChatScreen.signOuts != _signOutsAtOpen) return;
    try {
      await saveOfflineChat(OfflineChat(_offlineTurns));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The phone could not save this answer.')),
      );
    }
  }

  /// The newest message that is not from offline Kevin.
  String? get _lastSavedId {
    for (final message in messages.reversed) {
      if (!message.isOffline) return message.id;
    }
    return null;
  }

  /// Puts words that never reached the server back in the box, before
  /// anything the person typed in the meantime.
  void _putBack(String typed) {
    final typedSince = _input.text;
    _input.text = typedSince.isEmpty ? typed : '$typed\n$typedSince';
  }

  /// Quick asks and answers the chat server could not save (a new chat, or
  /// a failed save). They stay on the screen above what the server has.
  List<Message> _unsaved = const [];

  /// The newest message the server has: the parent of the next ask. Never an
  /// unsaved quick one or an offline one, which the server does not know.
  String? get _parentId {
    if (conversationId == null) return null;
    for (final m in messages.reversed) {
      if (!_unsaved.contains(m) && !m.isOffline) return m.id;
    }
    return null;
  }

  /// Calls a contact (call_ask.dart), or asks the errand server's quick door
  /// (Api.quick). When one of them did the ask, shows the answer, saves both
  /// into this chat if the chat exists, reads the answer out loud when that is
  /// on, and returns true.
  Future<bool> _quick(String text) async {
    final said = await callAnswer(text) ?? await widget.api.quick(text);
    if (said == null || !mounted) return false;
    final id = conversationId;
    final saved = id == null
        ? null
        : await widget.api.saveQuick(
            id,
            parentMessageId: _parentId,
            ask: text,
            answer: said,
          );
    if (!mounted) return true;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final answer = Message(
      id: saved ?? 'quick-$stamp',
      fromUser: false,
      text: said.text,
      tools: said.tools,
      pictures: const [],
      failed: false,
      music: said.steps,
      weather: said.weather,
    );
    if (saved != null) {
      await _reload(quiet: true);
      unawaited(_sort());
    } else {
      final pair = [
        Message(
          id: 'quick-ask-$stamp',
          fromUser: true,
          text: text,
          tools: const [],
          pictures: const [],
          failed: false,
        ),
        answer,
      ];
      setState(() {
        _unsaved = [..._unsaved, ...pair];
        messages = [...messages, ...pair];
      });
      _toEnd();
    }
    unawaited(_afterAnswer(answer));
    return true;
  }

  /// A spoken talk that goes on in this chat. Its words are here after.
  Future<void> _talk() async {
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VoiceScreen(
          api: widget.api,
          onSignedOut: widget.onSignedOut,
          conversationId: conversationId,
          parentMessageId: _parentId,
          onChat: (id) => conversationId = id,
        ),
      ),
    );
    if (mounted && conversationId != null) {
      await _open(quiet: true);
      await _sort();
    }
  }

  /// A small photo above the box, with an x to take it off the message.
  Widget _photoToSend(Photo p, VoidCallback remove) => Stack(
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.memory(
          p.bytes,
          height: 96,
          width: 96,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox(width: 96, height: 96),
        ),
      ),
      Positioned(
        right: 4,
        top: 4,
        child: Material(
          color: Colors.black54,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: remove,
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(
                Icons.close,
                size: 18,
                color: Colors.white,
                semanticLabel: 'Remove the photo',
              ),
            ),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    final items = <Widget>[
      for (final m in messages)
        _Bubble(
          message: m,
          api: widget.api,
          working: (waiting || _checkingReply) && m == messages.last,
        ),
      if (pending != null || waiting) ...[
        if (pending != null && _sendingPhotos.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 5, 16, 0),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in _sendingPhotos)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Image.memory(
                        p.bytes,
                        height: _sendingPhotos.length == 1 ? 180 : 96,
                        width: _sendingPhotos.length == 1 ? null : 96,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (pending != null)
          _Bubble(
            message: Message(
              id: '',
              fromUser: true,
              text: pending!,
              tools: const [],
              pictures: const [],
              documents: [for (final d in _sendingDocuments) d.name],
              failed: false,
            ),
            api: widget.api,
          ),
        if (_offlineWords case final words? when words.isNotEmpty)
          _Bubble(
            message: Message(
              id: '',
              fromUser: false,
              text: words,
              tools: const [],
              pictures: const [],
              failed: false,
              isOffline: true,
            ),
            api: widget.api,
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 16, 8),
            child: Row(
              children: [
                const KevinThinking(size: 84),
                const SizedBox(width: 6),
                Flexible(
                  child: SoftCard(
                    margin: EdgeInsets.zero,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: ThinkingWords(
                      style: TextStyle(
                        color: k.soft,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
      if (_unreadPart != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            _unreadPart!,
            textAlign: TextAlign.center,
            style: TextStyle(color: k.soft, fontWeight: FontWeight.w600),
          ),
        ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
    ];
    return Scaffold(
      body: NarrowSafeArea(
        child: Column(
          children: [
            Header(
              widget.conversation?.title ??
                  widget.offlineChat?.title ??
                  'Kevin',
            ),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : messages.isEmpty &&
                        pending == null &&
                        !waiting &&
                        error == null
                  ? ListView(
                      children: const [
                        SizedBox(height: 40),
                        Center(
                          child: KevinAvatar(size: 150, move: KevinMove.wave),
                        ),
                        Padding(
                          padding: EdgeInsets.all(20),
                          child: Text(
                            'What can I do for you?',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    )
                  // Built from the bottom up: when the keyboard opens and
                  // the list gets shorter, the newest messages stay in view
                  // and the older ones go off the top.
                  : ListView(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      children: items.reversed.toList(),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
              child: Container(
                padding: const EdgeInsets.fromLTRB(6, 4, 8, 4),
                decoration: BoxDecoration(
                  color: k.card,
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(color: k.edge, offset: const Offset(0, 3)),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (photos.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 2),
                        child: SizedBox(
                          height: 96,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.only(left: 4),
                            child: Row(
                              children: [
                                for (final (i, p) in photos.indexed)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: _photoToSend(p, () {
                                      setState(
                                        () => photos = [...photos]..removeAt(i),
                                      );
                                      _lookAtBox();
                                    }),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (documents.isNotEmpty)
                      Container(
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.fromLTRB(4, 10, 0, 2),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final document in documents)
                              DocumentChip(
                                document.name,
                                color: k.soft,
                                background: k.edge,
                                onRemove: () {
                                  setState(
                                    () =>
                                        documents = [...documents]
                                          ..remove(document),
                                  );
                                  _lookAtBox();
                                },
                              ),
                          ],
                        ),
                      ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        // Photos for Kevin: take one, or pick some. Or files.
                        if (phoneParts.value.camera)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: IconButton(
                              icon: const Icon(Icons.photo_camera_outlined),
                              tooltip: 'Take a photo for Kevin',
                              color: k.soft,
                              visualDensity: VisualDensity.compact,
                              onPressed: pending == null && !waiting
                                  ? () => _getPhoto(camera: true)
                                  : null,
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: PopupMenuButton<VoidCallback>(
                            icon: const Icon(Icons.add),
                            tooltip: 'Send Kevin photos or files',
                            iconColor: k.soft,
                            color: k.card,
                            style: const ButtonStyle(
                              visualDensity: VisualDensity.compact,
                            ),
                            enabled: pending == null && !waiting,
                            onSelected: (pick) => pick(),
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: () => _getPhoto(camera: false),
                                child: const Text('Photos'),
                              ),
                              PopupMenuItem(
                                value: _getFiles,
                                child: const Text('Files'),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _input,
                            focusNode: _focus,
                            // A new chat from "Ask Kevin anything": the person came
                            // here to type, so the keyboard is ready.
                            autofocus: widget.conversation == null,
                            minLines: 1,
                            maxLines: 5,
                            textCapitalization: TextCapitalization.sentences,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Message Kevin',
                              hintStyle: TextStyle(
                                color: k.soft.withValues(alpha: 0.75),
                                fontWeight: FontWeight.w700,
                              ),
                              filled: false,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 14,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          // One button. Empty box: a microphone. Words in the box:
                          // send.
                          // With the microphone off it is always "send". With an
                          // empty box a tap puts the cursor in the box to type.
                          child: typing || !phoneParts.value.mic
                              ? RoundButton(
                                  Icons.arrow_upward,
                                  tooltip: 'Send',
                                  onTap: pending == null && !waiting
                                      ? _sendOrType
                                      : null,
                                )
                              : RoundButton(
                                  Icons.mic,
                                  tooltip: 'Talk with Kevin',
                                  onTap: pending == null && !waiting
                                      ? _talk
                                      : null,
                                ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One message. Yours is coral and on the right. Kevin's is white, on the
/// left, with his head next to it.
class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.message,
    required this.api,
    this.working = false,
  });
  final Message message;
  final Api api;

  /// Kevin still writes this answer, so an empty one is not a failure yet.
  final bool working;

  /// True when there is nothing at all to show in Kevin's bubble.
  bool get _nothingToShow =>
      message.text.isEmpty &&
      message.tools.isEmpty &&
      message.pictures.isEmpty &&
      message.videos.isEmpty &&
      message.apps.isEmpty;

  bool get _couldNotAnswer {
    if (message.failed && message.text.isEmpty) return true;
    return _nothingToShow && !working;
  }

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    // A bubble is at most a part of the column, not of a wide tablet.
    final screen = MediaQuery.of(context).size.width;
    final width = screen < Narrow.wide ? screen : Narrow.wide;
    if (message.fromUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 5, 16, 5),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          constraints: BoxConstraints(maxWidth: width * 0.78),
          decoration: BoxDecoration(
            color: k.coral,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(24),
              topRight: Radius.circular(24),
              bottomLeft: Radius.circular(24),
              bottomRight: Radius.circular(6),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              // The photos the person sent. Gone after 30 days (the server
              // deletes them), and then nothing is shown. Several are small
              // squares side by side.
              if (message.pictures.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 8),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final p in message.pictures)
                        GestureDetector(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => PictureScreen(api: api, path: p),
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Image.network(
                              '${api.base}$p',
                              headers: api.pictureHeaders,
                              height: message.pictures.length == 1 ? 180 : 110,
                              width: message.pictures.length == 1 ? null : 110,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              for (final name in message.documents)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: DocumentChip(
                    name,
                    color: Colors.white,
                    background: Colors.white24,
                  ),
                ),
              SelectableText(
                message.text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 5, 16, 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          const KevinAvatar(size: 36, head: true, still: true),
          const SizedBox(width: 8),
          Flexible(
            child: SoftCard(
              margin: const EdgeInsets.only(bottom: 3),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              radius: const BorderRadius.only(
                topLeft: Radius.circular(24),
                topRight: Radius.circular(24),
                bottomLeft: Radius.circular(6),
                bottomRight: Radius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (message.isOffline)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Tag('Offline', icon: Icons.cloud_off),
                    ),
                  if (message.tools.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Tag(
                        'Used: ${message.tools.join(', ')}',
                        icon: Icons.check_circle,
                        kind: TagKind.green,
                      ),
                    ),
                  for (var i = 0; i < message.videos.length; i++)
                    _Clip(
                      api: api,
                      path: message.videos[i],
                      poster: i < message.pictures.length
                          ? message.pictures[i]
                          : null,
                    ),
                  // With a clip, the pictures are its first frames (above).
                  if (message.videos.isEmpty)
                    for (final p in message.pictures) ...[
                      // A tap opens the picture alone, where it can be looked
                      // at closely.
                      GestureDetector(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => PictureScreen(api: api, path: p),
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.network(
                            '${api.base}$p',
                            headers: api.pictureHeaders,
                            errorBuilder: (_, _, _) =>
                                const Text('(picture could not be loaded)'),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            SoftChip(
                              'Save',
                              icon: Icons.download,
                              onTap: () =>
                                  pictureAction(context, api, p, share: false),
                            ),
                            SoftChip(
                              'Share',
                              icon: Icons.share,
                              onTap: () =>
                                  pictureAction(context, api, p, share: true),
                            ),
                          ],
                        ),
                      ),
                    ],
                  // Apps Kevin found: a card that opens the store.
                  for (final a in message.apps) AppCardView(a),
                  if (message.weather != null)
                    WeatherCardView(message.weather!),
                  if (message.place != null) PlaceCardView(api, message.place!),
                  for (final id in message.proposals)
                    ProposalCard(api, id, key: ValueKey(id)),
                  if (message.text.isNotEmpty) KevinMarkdown(message.text),
                  if (_couldNotAnswer) const Text('Kevin could not answer.'),
                  // Google Play asks AI chat apps for a way to report an answer.
                  if (message.text.isNotEmpty || message.pictures.isNotEmpty)
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        tooltip: 'Report this answer',
                        visualDensity: VisualDensity.compact,
                        iconSize: 18,
                        color: k.soft,
                        icon: const Icon(Icons.flag_outlined),
                        onPressed: () => reportAnswer(context, message),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A clip in the chat: its first frame with a play button on it, and
/// buttons to save and share it.
class _Clip extends StatelessWidget {
  const _Clip({required this.api, required this.path, this.poster});
  final Api api;
  final String path;
  final String? poster;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    void play() => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VideoScreen(api: api, path: path),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Tooltip(
          message: 'Play the video',
          child: GestureDetector(
            onTap: play,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  poster == null
                      ? Container(height: 150, color: k.peach)
                      : Image.network(
                          '${api.base}$poster',
                          headers: api.pictureHeaders,
                          errorBuilder: (_, _, _) =>
                              Container(height: 150, color: k.peach),
                        ),
                  Container(
                    width: 62,
                    height: 62,
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow,
                      color: Colors.white,
                      size: 40,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SoftChip('Play', icon: Icons.play_arrow, onTap: play),
              SoftChip(
                'Save',
                icon: Icons.download,
                onTap: () => videoAction(context, api, path, share: false),
              ),
              SoftChip(
                'Share',
                icon: Icons.share,
                onTap: () => videoAction(context, api, path, share: true),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
