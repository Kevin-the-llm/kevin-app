// "What Kevin remembers": what the home server keeps for this person.
//
//   Waiting    important facts Kevin found. He uses one only after a yes
//   Reminders  what Kevin set on his own, from what he read, also those that
//              just rang. "Not useful" takes one back and stops others like it
//   Saved      what he remembers. The person can add, change and delete them
//   Kept away  what the server's guard kept from Kevin, without its words
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'look.dart';
import 'memory_questions.dart';
import 'reminders.dart';
import 'store.dart';

/// This app's name in the server's switches.
const chatSource = 'chat';

const _sourceNames = {
  'chat': 'a chat',
  'text': 'a text message',
  'email': 'an email',
  'calendar': 'the calendar',
};

/// "From an email", or nothing for an app this version does not know.
String fromWhere(String source) {
  final name = _sourceNames[source];
  return name == null ? '' : 'From $name';
}

/// A fact that waits for the person's yes.
class WaitingMemoryCard extends StatelessWidget {
  const WaitingMemoryCard(
    this.memory, {
    super.key,
    required this.onAnswer,
    this.onPeach = false,
  });
  final SavedMemory memory;
  final ValueChanged<bool> onAnswer;
  final bool onPeach;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    final text = Theme.of(context).textTheme;
    final where = fromWhere(memory.source);
    return SoftCard(
      onPeach: onPeach,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Tag('Remember this?', icon: Icons.help),
          const SizedBox(height: 8),
          Text(memory.content, style: text.titleMedium),
          if (where.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              memory.isFromOthers
                  ? '$where, in somebody else\'s words.'
                  : where,
              style: text.bodySmall?.copyWith(color: k.soft),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: PushButton('Yes', onTap: () => onAnswer(true))),
              const SizedBox(width: 10),
              Expanded(
                child: PushButton(
                  'No',
                  primary: false,
                  onTap: () => onAnswer(false),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Where the person types a memory. It stays open until the server took the
/// words, and says why when the server refuses them.
class MemoryDialog extends StatefulWidget {
  const MemoryDialog({super.key, required this.onSave, this.content = ''});

  /// The words so far. Empty for a new memory.
  final String content;
  final Future<void> Function(String content) onSave;

  @override
  State<MemoryDialog> createState() => _MemoryDialogState();
}

class _MemoryDialogState extends State<MemoryDialog> {
  late final _words = TextEditingController(text: widget.content);
  String? trouble;
  bool busy = false;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final content = _words.text.trim();
    if (busy || content.isEmpty) return;
    setState(() {
      busy = true;
      trouble = null;
    });
    try {
      await widget.onSave(content);
      if (mounted) Navigator.pop(context, true);
    } on SignedOut {
      if (mounted) Navigator.pop(context, false);
    } on ApiError catch (error) {
      _show(_whyNot(error));
    } catch (_) {
      _show('That did not work. Try again.');
    }
  }

  String _whyNot(ApiError error) {
    if (error.status == 422) {
      return 'Kevin cannot remember this: ${error.message}.';
    }
    if (error.status == 403) {
      return 'Several people use this login, so it has no memory of its own.';
    }
    if (error.status == 404) {
      return 'This memory is gone, or the server is too old to change it.';
    }
    return 'That did not work. Try again.';
  }

  void _show(String words) {
    if (!mounted) return;
    setState(() {
      busy = false;
      trouble = words;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // Closed during a save, the page would not show what was saved.
    canPop: !busy,
    child: AlertDialog(
      title: Text(
        widget.content.isEmpty ? 'Add a memory' : 'Change this memory',
      ),
      content: TextField(
        controller: _words,
        autofocus: true,
        minLines: 2,
        maxLines: 6,
        maxLength: 2000,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          hintText: 'For example: I like short answers',
          errorText: trouble,
          errorMaxLines: 4,
          counterText: '',
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: busy ? null : _save, child: const Text('Save')),
      ],
    ),
  );
}

class MemoryScreen extends StatefulWidget {
  const MemoryScreen({super.key, required this.api, required this.onSignedOut});
  final Api api;
  final VoidCallback onSignedOut;

  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  /// Null while the lists load.
  List<SavedMemory>? memories;
  List<Reminder> reminders = [];

  List<HeldItem> held = [];
  String? trouble;

  /// True while an action runs: a second tap then does nothing.
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final foundMemories = await widget.api.memories();
      final foundReminders = await widget.api.reminders();
      final foundHeld = await widget.api.heldItems();
      // The server goes on listing one that rang.
      final notUseful = await Store.notUseful();
      if (!mounted) return;
      setState(() {
        memories = foundMemories;
        reminders = foundReminders
            .where((one) => one.source != null && !notUseful.contains(one.id))
            .toList();
        held = foundHeld;
        trouble = null;
      });
    } on SignedOut {
      if (mounted) widget.onSignedOut();
    } catch (_) {
      if (mounted) {
        setState(
          () => trouble = 'The app cannot get what Kevin remembers now.',
        );
      }
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    if (busy) return;
    busy = true;
    try {
      await action();
      await _load();
    } on SignedOut {
      if (mounted) widget.onSignedOut();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('That did not work. Try again.')),
        );
      }
      // It may be gone already, from another phone.
      await _load();
    } finally {
      busy = false;
    }
  }

  Future<void> _undoReminder(Reminder reminder) => _act(() async {
    await widget.api.undoReminder(reminder.id);
    // Also takes back the alarm on this phone.
    await refreshReminders(widget.api);
  });

  Future<void> _markNotUseful(Reminder reminder) => _act(() async {
    await widget.api.reminderNotUseful(reminder.id);
    await _hide(reminder.id);
    // Also takes back the alarm on this phone.
    await refreshReminders(widget.api);
  });

  /// Keeps only what is still on the page, so the list does not grow.
  Future<void> _hide(String id) async {
    final listed = (await widget.api.reminders()).map((one) => one.id).toSet();
    final hidden = await Store.notUseful();
    await Store.setNotUseful({...hidden.intersection(listed), id});
  }

  /// Lets the person type a new memory, or other words for [memory].
  Future<void> _write([SavedMemory? memory]) async {
    var isSignedOut = false;
    final isSaved = await showDialog<bool>(
      context: context,
      builder: (context) => MemoryDialog(
        content: memory?.content ?? '',
        onSave: (content) async {
          try {
            if (memory == null) {
              await widget.api.addMemory(content);
            } else {
              await widget.api.changeMemory(memory.name, content);
            }
          } on SignedOut {
            isSignedOut = true;
            rethrow;
          }
        },
      ),
    );
    if (!mounted) return;
    if (isSignedOut) {
      widget.onSignedOut();
    } else if (isSaved == true) {
      await _load();
    }
  }

  /// Asks first: a deleted memory cannot come back.
  Future<void> _delete(SavedMemory memory) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Forget this?'),
        content: Text(memory.content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Forget'),
          ),
        ],
      ),
    );
    if (yes == true) await _act(() => widget.api.deleteMemory(memory.name));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: NarrowSafeArea(
      child: Column(
        children: [
          const Header('What Kevin remembers'),
          Expanded(
            child: RefreshIndicator(onRefresh: _load, child: _list()),
          ),
        ],
      ),
    ),
  );

  Widget _list() {
    final all = memories;
    if (all == null && trouble == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        if (trouble != null) ...[
          Text(trouble!),
          TextButton(onPressed: _load, child: const Text('Try again')),
        ],
        if (all != null) ..._sections(all),
      ],
    );
  }

  List<Widget> _sections(List<SavedMemory> all) {
    final waiting = all.where((memory) => memory.waits).toList();
    final saved = all.where((memory) => !memory.waits).toList();
    return [
      for (final memory in waiting)
        WaitingMemoryCard(
          memory,
          onAnswer: (keep) => _act(() async {
            await widget.api.answerMemory(memory.name, keep);
            await closeQuestion(memory.name);
          }),
        ),
      if (reminders.isNotEmpty) _title('Reminders Kevin set on his own'),
      for (final reminder in reminders)
        _row(
          reminder.text,
          '${_when(reminder.at)}. ${fromWhere(reminder.source!)}',
          _reminderButtons(reminder),
        ),
      _title('Saved'),
      Align(
        alignment: Alignment.centerLeft,
        child: SoftChip('Add a memory', icon: Icons.add, onTap: _write),
      ),
      const SizedBox(height: 10),
      if (saved.isEmpty) const Text('Nothing yet.'),
      for (final memory in saved)
        _row(
          memory.content,
          memory.isShared ? 'For the household' : fromWhere(memory.source),
          memory.canChange ? _changeButtons(memory) : null,
        ),
      if (held.isNotEmpty) _title('Kept away from Kevin'),
      for (final item in held)
        _row(
          '${fromWhere(item.source)}: ${item.reason}',
          item.at == null ? '' : _when(item.at!),
          null,
        ),
    ];
  }

  /// One that rang cannot be undone any more.
  Widget _reminderButtons(Reminder reminder) => Wrap(
    spacing: 8,
    children: [
      if (reminder.at.isAfter(DateTime.now()))
        SoftChip(
          'Undo',
          icon: Icons.undo,
          onTap: () => _undoReminder(reminder),
        ),
      SoftChip(
        'Not useful',
        icon: Icons.thumb_down_outlined,
        onTap: () => _markNotUseful(reminder),
      ),
    ],
  );

  Widget _changeButtons(SavedMemory memory) => Wrap(
    spacing: 8,
    children: [
      SoftChip(
        'Change',
        icon: Icons.edit_outlined,
        onTap: () => _write(memory),
      ),
      SoftChip(
        'Forget',
        icon: Icons.delete_outline,
        onTap: () => _delete(memory),
      ),
    ],
  );

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  /// One thing with a small line under it, and maybe a button.
  Widget _row(String words, String small, Widget? button) {
    final k = KevinColors.of(context);
    final text = Theme.of(context).textTheme;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(words, style: text.bodyMedium),
          if (small.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(small, style: text.bodySmall?.copyWith(color: k.soft)),
          ],
          if (button != null) ...[const SizedBox(height: 8), button],
        ],
      ),
    );
  }

  String _when(DateTime moment) {
    final day = MaterialLocalizations.of(context).formatMediumDate(moment);
    return '$day, ${phoneTime(context, TimeOfDay.fromDateTime(moment))}';
  }
}
