// "Kevin watches": one screen with two lists from the errand server.
// (Questions only a person may answer are on the home screen, today.dart.)
//
//   Now     what Kevin watches for this person; each can be undone
//   Diary   everything the errand server did for this person, newest first.
//           A to-do or calendar entry can be undone; a nudge can be muted.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'found_in.dart';
import 'kevin_avatar.dart';
import 'look.dart';
import 'store.dart';

/// The [errands] this person has not seen on "Kevin watches" yet.
Future<List<Errand>> newErrands(List<Errand> errands) async {
  final seen = await Store.seenErrands();
  return errands.where((errand) => !seen.contains(errand.id)).toList();
}

/// Remembers that this person has seen [errands]. Ones no longer listed are
/// forgotten, so the saved list stays short.
Future<void> markErrandsSeen(List<Errand> errands) =>
    Store.setSeenErrands({for (final errand in errands) errand.id});

class WatchScreen extends StatefulWidget {
  const WatchScreen({
    super.key,
    required this.api,
    required this.onSignedOut,
    required this.onAsk,
    this.diary = false,
  });
  final Api api;
  final VoidCallback onSignedOut;

  /// Opens a new chat: an errand starts with a sentence to Kevin.
  final VoidCallback onAsk;

  /// Start on the Diary list.
  final bool diary;
  @override
  State<WatchScreen> createState() => _WatchState();
}

class _WatchState extends State<WatchScreen> {
  late int tab = widget.diary ? 1 : 0;
  int? count;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: NarrowSafeArea(
      child: Column(
        children: [
          const Header(
            'Kevin watches',
            trailing: KevinAvatar(
              size: 52,
              turn: 0.5,
              still: true,
              shadow: false,
            ),
          ),
          Segments(
            [count == null ? 'Now' : 'Now · $count', 'Diary'],
            index: tab,
            onPick: (i) => setState(() => tab = i),
          ),
          Expanded(
            child: IndexedStack(
              index: tab,
              children: [
                ErrandsScreen(
                  api: widget.api,
                  onSignedOut: widget.onSignedOut,
                  visible: tab == 0,
                  onCount: (n) => setState(() => count = n),
                ),
                ActivityScreen(
                  api: widget.api,
                  onSignedOut: widget.onSignedOut,
                  visible: tab == 1,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
            child: AskBar(
              'Ask Kevin to watch something',
              icon: Icons.add,
              onTap: widget.onAsk,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Loads a list when it becomes visible, and on pull-to-refresh.
abstract class _ListState<W extends _Tab, T> extends State<W> {
  List<T>? items;
  String? error;

  Future<List<T>> fetch();

  @override
  void initState() {
    super.initState();
    if (widget.visible) load();
  }

  @override
  void didUpdateWidget(W old) {
    super.didUpdateWidget(old);
    if (widget.visible && !old.visible) load();
  }

  Future<void> load() async {
    try {
      final list = await fetch();
      if (mounted) {
        setState(() {
          items = list;
          error = null;
        });
      }
    } on NotForThisAccount {
      if (mounted) {
        setState(
          () => error =
              "Errands and the diary are for the owners' "
              'accounts.',
        );
      }
    } on SignedOut {
      widget.onSignedOut();
    } catch (_) {
      if (mounted) {
        setState(() => error = 'The app cannot reach the errand server.');
      }
    }
  }

  /// True while an action runs: a second tap then does nothing.
  bool busy = false;

  /// Run [action], then load the list again. A failed action keeps the list
  /// and says so in a short note at the bottom.
  Future<void> act(Future<void> Function() action) async {
    if (busy) return;
    busy = true;
    try {
      await action();
    } on SignedOut {
      busy = false;
      widget.onSignedOut();
      return;
    } catch (_) {
      busy = false;
      tell('That did not work. Try again.');
      return;
    }
    // Still busy while the list reloads: a tap now would be on the old list.
    try {
      await load();
    } finally {
      busy = false;
    }
  }

  /// A short note at the bottom of the screen.
  void tell(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Widget page(String empty, Widget Function(T) row) => Material(
    type: MaterialType.transparency,
    child: RefreshIndicator(
      onRefresh: load,
      child: error != null
          ? ListView(
              children: [
                Padding(padding: const EdgeInsets.all(24), child: Text(error!)),
              ],
            )
          : items == null
          // No spinner on a list nobody is looking at: it would keep
          // animating behind the visible one.
          ? (widget.visible
                ? const Center(child: CircularProgressIndicator())
                : const SizedBox.shrink())
          : items!.isEmpty
          ? ListView(
              children: [
                const SizedBox(height: 24),
                const Center(child: KevinAvatar(size: 140)),
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(empty, textAlign: TextAlign.center),
                ),
              ],
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
              itemCount: items!.length,
              itemBuilder: (_, i) => row(items![i]),
            ),
    ),
  );
}

abstract class _Tab extends StatefulWidget {
  const _Tab({
    super.key,
    required this.api,
    required this.onSignedOut,
    required this.visible,
  });
  final Api api;
  final VoidCallback onSignedOut;
  final bool visible;
}

// --- Now -----------------------------------------------------------------------

class ErrandsScreen extends _Tab {
  const ErrandsScreen({
    super.key,
    required super.api,
    required super.onSignedOut,
    required super.visible,
    this.onCount,
  });

  /// Told how many errands there are, each time the list is read.
  final ValueChanged<int>? onCount;
  @override
  State<ErrandsScreen> createState() => _ErrandsState();
}

/// A picture for an errand, from the words the server wrote about it.
(IconData, TagKind) errandLook(String text) {
  final t = text.toLowerCase();
  bool has(List<String> words) => words.any(t.contains);
  if (has(['weather', 'rain', 'snow', 'storm', 'forecast'])) {
    return (Icons.cloud, TagKind.blue);
  }
  if (has(['price', r'$', 'cost', 'number', 'below', 'above'])) {
    return (Icons.sell, TagKind.yellow);
  }
  if (has(['remind', 'calendar', 'event', 'to-do'])) {
    return (Icons.event, TagKind.purple);
  }
  return (Icons.article, TagKind.green);
}

class _ErrandsState extends _ListState<ErrandsScreen, Errand> {
  @override
  Future<List<Errand>> fetch() async {
    final list = await widget.api.errands();
    widget.onCount?.call(list.length);
    unawaited(markErrandsSeen(list));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    final text = Theme.of(context).textTheme;
    return page('No errands. Ask Kevin in a chat, for example: '
        '"Tell me when this page changes" or "Remind me tomorrow at 5".', (e) {
      final (icon, kind) = errandLook(e.text);
      final waits = e.state == 'waiting';
      return SoftCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(icon, kind),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.text, style: text.titleMedium),
                  const SizedBox(height: 3),
                  Text(
                    waits
                        ? 'Waits for your answer on the home screen'
                        : 'Last look: ${e.lastResult ?? 'not yet'}',
                    style: text.bodySmall?.copyWith(color: k.soft),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      SoftChip(
                        'Undo',
                        icon: Icons.undo,
                        onTap: () => act(() => widget.api.undoErrand(e.id)),
                      ),
                      const Spacer(),
                      waits
                          ? const Tag('Asks')
                          : const Tag('On', kind: TagKind.green),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    });
  }
}

// --- Diary ---------------------------------------------------------------------

class ActivityScreen extends _Tab {
  const ActivityScreen({
    super.key,
    required super.api,
    required super.onSignedOut,
    required super.visible,
  });
  @override
  State<ActivityScreen> createState() => _ActivityState();
}

const _words = {
  'created': 'Errand set up',
  'fired': 'Found',
  'asked': 'Asked you',
  'approved': 'You allowed',
  'denied': 'You denied',
  'refused': 'Refused',
  'cancelled': 'Stopped',
  'expired': 'Ended',
  'look-failed': 'Could not look',
  'not-understood': 'Not understood',
  'would-push': 'Would have sent to your phone',
  'pushed': 'Sent to your phone',
  'push-failed': 'Could not send to your phone',
  'push-skipped': 'Not sent (no phone set up)',
  'todo-added': 'Added to the to-do list',
  'event-added': 'Added to the calendar',
  'todo-undone': 'Taken off the to-do list',
  'event-undone': 'Taken off the calendar',
  'nudge': 'Nudge',
  'muted': 'You stopped nudges about',
  'unmuted': 'You allowed nudges about',
  'quiet-hours': 'Your quiet hours are now',
  'weather-place': 'Your weather is now for',
  // What Kevin did in the house at once, without the chat model (Api.quick).
  'quick-lights': 'Lights',
  'quick-home': 'Done at home',
};

const _undoable = {'todo-added', 'event-added'};

TagKind _kind(String what) => switch (what) {
  'fired' || 'approved' || 'todo-added' || 'event-added' => TagKind.green,
  'nudge' || 'pushed' || 'would-push' => TagKind.blue,
  'asked' ||
  'refused' ||
  'denied' ||
  'look-failed' ||
  'push-failed' ||
  'not-understood' => TagKind.yellow,
  'quick-lights' || 'quick-home' => TagKind.green,
  _ => TagKind.purple,
};

class _ActivityState extends _ListState<ActivityScreen, ActivityItem> {
  @override
  Future<List<ActivityItem>> fetch() => widget.api.activity();

  String _when(DateTime? t) {
    if (t == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    final time = phoneTime(context, TimeOfDay.fromDateTime(t));
    return '${t.year}-${two(t.month)}-${two(t.day)} $time';
  }

  /// Ask for one word; nudges that contain it stop.
  Future<void> _mute() async {
    final word = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Stop nudges about what?'),
        content: TextField(
          controller: word,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'One word, for example: weather',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Stop them'),
          ),
        ],
      ),
    );
    final text = word.text.trim();
    if (ok != true) return;
    if (text.length < 3) {
      tell('Type a word of 3 letters or more.');
      return;
    }
    await act(() => widget.api.muteNudges(text));
  }

  Widget? _button(ActivityItem a) {
    final n = a.n;
    if (n != null && _undoable.contains(a.what)) {
      return SoftChip(
        'Undo',
        icon: Icons.undo,
        onTap: () => act(() => widget.api.undoActivity(n)),
      );
    }
    if (a.what == 'nudge') {
      return SoftChip('Mute', icon: Icons.notifications_off, onTap: _mute);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    final text = Theme.of(context).textTheme;
    return page('Nothing yet.', (a) {
      final button = _button(a);
      return SoftCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        margin: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Tag(_words[a.what] ?? a.what, kind: _kind(a.what)),
                ),
                const SizedBox(width: 8),
                Text(
                  _when(a.at),
                  style: text.bodySmall?.copyWith(color: k.soft),
                ),
              ],
            ),
            if (a.detail.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(a.detail, style: text.bodyMedium),
            ],
            if (fromWhere(a.source ?? '').isNotEmpty)
              Text(
                fromWhere(a.source!),
                style: text.bodySmall?.copyWith(color: k.soft),
              ),
            OpenFoundChip(a.link),
            if (button != null) ...[const SizedBox(height: 8), button],
          ],
        ),
      );
    });
  }
}
