// The home screen, "Kevin's place". Kevin stands on a hill and says hello.
// Under him is the card of the day (brief_card.dart), then the things that
// wait for this person:
//
//   questions   "May I read example.com for you?" with Yes and No.
//               They are asked here and never in the chat, so Kevin cannot
//               answer his own question.
//   proposals   something Kevin wants to do, with a card to say yes or no
//   memories    an important fact Kevin found, with Yes and No
//   tasks       something to do that Kevin found, with Yes and No
//   news        nudges and things an errand found, from the last day
//
// There is no tab bar. Three buttons at the top open the chats, the errands
// and the settings. The bar at the bottom starts a new chat.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'brief.dart';
import 'brief_card.dart';
import 'errands.dart';
import 'found_in.dart';
import 'found_task.dart';
import 'kevin_avatar.dart';
import 'look.dart';
import 'memory.dart';
import 'memory_questions.dart';
import 'proposal.dart';
import 'proposal_card.dart';
import 'settings.dart';
import 'stage.dart';
import 'task_questions.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({
    super.key,
    required this.api,
    required this.onSignedOut,
    required this.onAsk,
    required this.onOpenErrands,
    this.onOpenBrief,
    this.onOpenChats,
    this.onOpenSettings,
    this.onTalk,
    this.visible = true,
  });
  final Api api;
  final VoidCallback onSignedOut;
  final bool visible;

  /// Each one opens another screen. The home screen loads again after.
  final FutureOr<void> Function() onAsk, onOpenErrands;
  final FutureOr<void> Function()? onOpenChats,
      onOpenSettings,
      onTalk,
      onOpenBrief;
  @override
  State<TodayScreen> createState() => _TodayState();
}

class _TodayState extends State<TodayScreen> with WidgetsBindingObserver {
  List<Approval> questions = [];
  List<SavedMemory> waiting = [];
  List<FoundTask> foundTasks = [];

  /// What Kevin wants to do and this person has not answered yet.
  List<Proposal> openProposals = [];

  /// The cards on the screen. One that was just answered stays for its Undo.
  List<String> proposalCards = [];

  List<ActivityItem> news = [];
  List<Errand> watching = [];

  /// The number on the Errands button.
  int newErrandCount = 0;
  bool loaded = false, offline = false;

  /// False when the chat server does not answer either, so a chat cannot
  /// work. Null while the app checks that.
  bool? canChat;

  /// Goes up with each load, so a late check cannot change a newer one.
  int _loads = 0;
  KevinMove move = KevinMove.wave;
  Weather? weather;

  /// Null until it loaded.
  Brief? brief;
  Timer? _weatherTimer;

  /// Counts the touches. Kevin stops his show when a finger comes down.
  final touches = ValueNotifier(0);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    proposalChanges.removeListener(_proposalsChanged);
    _weatherTimer?.cancel();
    touches.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    proposalChanges.addListener(_proposalsChanged);
    if (widget.visible) load();
    // The home screen can stay open all day: ask for the weather again.
    if (KevinAvatar.live) {
      _weatherTimer = Timer.periodic(
        const Duration(minutes: 30),
        (_) => _loadWeather(),
      );
    }
  }

  Future<void> _loadWeather() async {
    try {
      final w = await widget.api.weather();
      if (mounted) setState(() => weather = w);
    } catch (_) {
      // No weather is fine: the sky then shows only the time of day.
    }
  }

  /// Every account can have it.
  Future<void> _loadBrief() async {
    try {
      final newBrief = await getBrief(widget.api, DateTime.now());
      if (mounted) setState(() => brief = newBrief);
    } on SignedOut {
      if (mounted) widget.onSignedOut();
    }
  }

  /// The phone slept, maybe over midnight, and timers do not run in sleep:
  /// ask again when the app comes back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.visible) {
      unawaited(_loadWeather());
      unawaited(_loadBrief());
      // One may be answered by now, in its notification.
      unawaited(_loadWaiting());
      unawaited(_loadFoundTasks());
      unawaited(_loadProposals());
    }
  }

  @override
  void didUpdateWidget(TodayScreen old) {
    super.didUpdateWidget(old);
    if (widget.visible && !old.visible) load();
  }

  Future<void> load() async {
    _loads++;
    unawaited(_loadWeather());
    unawaited(_loadBrief());
    unawaited(_loadWaiting());
    unawaited(_loadFoundTasks());
    unawaited(_loadProposals());
    try {
      final q = await widget.api.approvals();
      final e = await widget.api.errands();
      final a = await widget.api.activity();
      final dayAgo = DateTime.now().subtract(const Duration(hours: 24));
      if (!mounted) return;
      setState(() {
        questions = q;
        watching = e;
        news = [
          for (final row in a)
            if ((row.what == 'nudge' || row.what == 'fired') &&
                (row.at?.isAfter(dayAgo) ?? false))
              row,
        ].take(3).toList();
        loaded = true;
        offline = false;
      });
      unawaited(_countNewErrands());
    } on NotForThisAccount {
      // Not an owner's account: no errands, nothing to show, nothing wrong.
      if (mounted) {
        setState(() {
          loaded = true;
          offline = false;
        });
      }
    } on SignedOut {
      widget.onSignedOut();
    } catch (_) {
      await _showOffline();
    }
  }

  /// On its own, so a slow phone storage does not hold up the home screen.
  Future<void> _countNewErrands() async {
    final unseen = await newErrands(watching);
    if (mounted) setState(() => newErrandCount = unseen.length);
  }

  /// The memories that wait for a yes. Every account can have them.
  Future<void> _loadWaiting() async {
    try {
      final all = await widget.api.memories();
      if (!mounted) return;
      setState(() {
        waiting = all.where((memory) => memory.waits).toList();
      });
    } catch (_) {
      // A server without the inbox has none.
    }
  }

  /// The tasks that wait for a yes. Every account can have them.
  Future<void> _loadFoundTasks() async {
    try {
      final all = await widget.api.foundTasks();
      if (mounted) setState(() => foundTasks = all);
    } catch (_) {
      // An older server finds none.
    }
  }

  /// The cards of answered ones stay until the home screen loads again.
  Future<void> _proposalsChanged() => _loadProposals(keepAnswered: true);

  /// Every account can have them.
  Future<void> _loadProposals({bool keepAnswered = false}) async {
    try {
      final all = await widget.api.proposals();
      if (!mounted) return;
      setState(() {
        openProposals = all.where((proposal) => proposal.canShow).toList();
        final cards = keepAnswered ? [...proposalCards] : <String>[];
        for (final proposal in openProposals) {
          if (!cards.contains(proposal.id)) cards.add(proposal.id);
        }
        proposalCards = cards;
      });
    } catch (_) {
      // An older server has none.
    }
  }

  Future<void> _answerMemory(SavedMemory memory, bool keep) async {
    try {
      await widget.api.answerMemory(memory.name, keep);
      await closeQuestion(memory.name);
    } on SignedOut {
      widget.onSignedOut();
      return;
    } on ApiError {
      // The server answers, so it is not down. Another phone may have said
      // yes or no already.
      await _loadWaiting();
      return;
    } catch (_) {
      await _showOffline();
      return;
    }
    if (mounted) setState(() => waiting = [...waiting]..remove(memory));
  }

  Future<void> _answerTask(FoundTask task, bool keep) async {
    try {
      await widget.api.answerFoundTask(task.id, keep);
      await closeTaskQuestion(task.id);
    } on SignedOut {
      widget.onSignedOut();
      return;
    } on ApiError catch (problem) {
      // Another phone may have answered. Otherwise it still waits, and the
      // server says why, like a person who never opened Kevin Tasks.
      if (problem.status != 404) _say(problem.message);
      await _loadFoundTasks();
      return;
    } catch (_) {
      await _showOffline();
      return;
    }
    if (mounted) setState(() => foundTasks = [...foundTasks]..remove(task));
  }

  void _say(String words) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(words)));
  }

  /// Says what does not answer: only the errand server, or everything.
  Future<void> _showOffline() async {
    if (!mounted) return;
    final thisLoad = _loads;
    setState(() {
      loaded = true;
      offline = true;
      canChat = null;
    });
    final chatServerAnswers = await _chatServerAnswers();
    if (!mounted || thisLoad != _loads) return;
    setState(() => canChat = chatServerAnswers);
  }

  String get _offlineWords => switch (canChat) {
    true => 'The errand server does not answer. You can still chat.',
    false => 'The app cannot reach the server.',
    null => 'The errand server does not answer.',
  };

  Future<bool> _chatServerAnswers() async {
    try {
      return await widget.api.reachable().timeout(const Duration(seconds: 10));
    } catch (_) {
      return false;
    }
  }

  Future<void> _answer(Approval a, bool allow) async {
    try {
      await widget.api.answerApproval(a.id, allow);
      if (mounted && allow) setState(() => move = KevinMove.cheer);
    } on SignedOut {
      widget.onSignedOut();
      return;
    } catch (_) {
      await _showOffline();
      return;
    }
    await load();
  }

  Future<void> _go(FutureOr<void> Function()? open) async {
    if (open == null) return;
    await open();
    if (mounted) await load();
  }

  /// Opening the list is seeing it, even when it then fails to load.
  Future<void> _openErrands() async {
    setState(() => newErrandCount = 0);
    // Empty before the first load: saving that would forget what was seen.
    if (watching.isNotEmpty) unawaited(markErrandsSeen(watching));
    await _go(widget.onOpenErrands);
  }

  String get _hello {
    final h = DateTime.now().hour;
    return h < 12
        ? 'Good morning!'
        : h < 18
        ? 'Good afternoon!'
        : 'Good evening!';
  }

  String get _summary {
    if (!loaded) return 'One moment...';
    final n =
        questions.length +
        openProposals.length +
        waiting.length +
        foundTasks.length +
        news.length;
    if (n == 0 && offline) return 'I cannot look for news now.';
    if (n == 0) return 'Nothing waits for you.';
    return 'I have $n ${n == 1 ? 'thing' : 'things'} for you.';
  }

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    final text = Theme.of(context).textTheme;
    final darkTheme = Theme.of(context).brightness == Brightness.dark;
    final sky = Sky.at(
      KevinStage.now(),
      k,
      darkTheme: darkTheme,
      weather: weather?.sky,
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // At night the top of the screen is dark, so the clock must be light.
      value: sky.dark || darkTheme
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => touches.value++,
        child: _screen(context, k, text, sky),
      ),
    );
  }

  Widget _screen(BuildContext context, KevinColors k, TextTheme text, Sky sky) {
    // On a tablet the cards stay in a column in the middle.
    final side = Narrow.side(MediaQuery.of(context).size.width);
    return Scaffold(
      backgroundColor: k.peach,
      body: Column(
        children: [
          ColoredBox(
            color: sky.top,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                child: Row(
                  children: [
                    SquareButton(
                      Icons.forum,
                      tooltip: 'Chats',
                      onTap: () => _go(widget.onOpenChats),
                    ),
                    Expanded(
                      child: weather == null || weather!.label.isEmpty
                          ? const SizedBox()
                          : Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Text(
                                weather!.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.labelLarge?.copyWith(
                                  color: sky.dark ? Colors.white : k.soft,
                                ),
                              ),
                            ),
                    ),
                    SquareButton(
                      Icons.checklist,
                      tooltip: 'Errands',
                      count: newErrandCount,
                      onTap: _openErrands,
                    ),
                    const SizedBox(width: 10),
                    SquareButton(
                      Icons.settings,
                      tooltip: 'Settings',
                      onTap: () => _go(widget.onOpenSettings),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: load,
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  KevinStage(
                    hello: '$_hello\n$_summary',
                    move: move,
                    touches: touches,
                    weather: weather,
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, 0, side, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (brief case final brief? when brief.hasAnyPart)
                          BriefCard(
                            brief,
                            onTap: () => _go(widget.onOpenBrief),
                          ),
                        for (final q in questions)
                          SoftCard(
                            onPeach: true,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Tag('Question', icon: Icons.help),
                                const SizedBox(height: 8),
                                Text(q.question, style: text.titleMedium),
                                const SizedBox(height: 3),
                                Text(
                                  'A yes lets Kevin read this site for your '
                                  'errands, now and later. He cannot log in or '
                                  'buy anything.',
                                  style: text.bodySmall?.copyWith(
                                    color: k.soft,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                      child: PushButton(
                                        'Yes, allow',
                                        onTap: () => _answer(q, true),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: PushButton(
                                        'No',
                                        primary: false,
                                        onTap: () => _answer(q, false),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        for (final id in proposalCards)
                          ProposalCard(
                            widget.api,
                            id,
                            key: ValueKey(id),
                            onPeach: true,
                          ),
                        for (final memory in waiting)
                          WaitingMemoryCard(
                            memory,
                            onPeach: true,
                            onAnswer: (keep) => _answerMemory(memory, keep),
                          ),
                        for (final task in foundTasks)
                          FoundTaskCard(
                            task,
                            onAnswer: (keep) => _answerTask(task, keep),
                          ),
                        for (final n in news)
                          SoftCard(
                            onPeach: true,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                n.what == 'nudge'
                                    ? const Tag(
                                        'Heads up',
                                        icon: Icons.lightbulb,
                                        kind: TagKind.blue,
                                      )
                                    : const Tag(
                                        'Kevin found',
                                        icon: Icons.notifications,
                                        kind: TagKind.green,
                                      ),
                                const SizedBox(height: 8),
                                Text(n.detail, style: text.titleMedium),
                                if (fromWhere(n.source ?? '').isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    fromWhere(n.source!),
                                    style: text.bodySmall?.copyWith(
                                      color: k.soft,
                                    ),
                                  ),
                                ],
                                OpenFoundChip(n.link),
                              ],
                            ),
                          ),
                        if (offline)
                          SoftCard(
                            onPeach: true,
                            child: Row(
                              children: [
                                Icon(Icons.cloud_off, color: k.soft),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    _offlineWords,
                                    style: text.bodyMedium,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(side, 6, side, 16),
              // One button: a microphone to talk. A tap on the words opens
              // the chat, where the same button becomes "send" when you type.
              child: AskBar(
                'Ask Kevin anything',
                onPeach: true,
                onTap: () => _go(widget.onAsk),
                onMic: widget.onTalk == null || !phoneParts.value.mic
                    ? null
                    : () => _go(widget.onTalk),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
