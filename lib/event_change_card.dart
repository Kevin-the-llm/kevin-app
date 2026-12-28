// The card of an event that Kevin should move or delete. It shows the event as
// Kevin Calendar has it, never as the chat says it.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'event_changes.dart';
import 'event_time.dart';
import 'look.dart';
import 'proposal.dart';

class EventChangeCard extends StatefulWidget {
  const EventChangeCard(
    this.api,
    this.proposal, {
    super.key,
    required this.act,
    required this.isBusy,
    required this.onDrop,
    this.onPeach = false,
  });
  final Api api;
  final Proposal proposal;

  /// Runs what a tap asks for, one at a time, and loads the proposal again.
  final Future<void> Function(Future<void> Function() action) act;
  final bool isBusy;
  final VoidCallback onDrop;
  final bool onPeach;

  @override
  State<EventChangeCard> createState() => _EventChangeCardState();
}

class _EventChangeCardState extends State<EventChangeCard> {
  /// Null while the app looks for the event.
  EventLookup? found;

  /// The event that the person tapped, when several fit.
  String? pickedId;

  /// Goes up with each search, so a late answer cannot change a newer one.
  int _searches = 0;

  Proposal get proposal => widget.proposal;
  bool get isMove => proposal.kind == 'event_move';

  /// What the app started to do. A second try must be the same.
  EventChange? get started => EventChange.from(proposal.result);

  /// True while the event is still to be found.
  bool get _mustLook =>
      proposal.state == 'open' ||
      (proposal.state == 'failed' && started == null);

  @override
  void initState() {
    super.initState();
    if (_mustLook) _look();
  }

  @override
  void didUpdateWidget(EventChangeCard old) {
    super.didUpdateWidget(old);
    if (_mustLook && old.proposal != proposal) _look();
  }

  Future<void> _look() async {
    final thisSearch = ++_searches;
    EventLookup lookup;
    try {
      lookup = await lookUpEvent(widget.api, proposal, pickedId: pickedId);
    } catch (_) {
      lookup = const EventLookup(
        problem: 'The app cannot reach your calendar now.',
      );
    }
    if (mounted && thisSearch == _searches) setState(() => found = lookup);
  }

  void _pick(FoundEvent event) {
    pickedId = event.id;
    unawaited(_look());
  }

  void _change(EventChange change) =>
      unawaited(widget.act(() => changeEvent(widget.api, proposal, change)));

  void _undo(EventChange change) =>
      unawaited(widget.act(() => undoChange(widget.api, proposal, change)));

  @override
  Widget build(BuildContext context) {
    if (_mustLook && found == null) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final change = _mustLook ? found!.change : started;
    final note = _note(change);
    final buttons = _buttons(change);
    return SoftCard(
      onPeach: widget.onPeach,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _tag(),
          const SizedBox(height: 8),
          Text(
            change?.title ?? '${proposal.content['title']}',
            style: text.titleMedium,
          ),
          const SizedBox(height: 3),
          if (change != null) ..._times(change),
          if (_mustLook) ..._choices(),
          if (note.isNotEmpty)
            Text(
              note,
              style: text.bodySmall?.copyWith(
                color: KevinColors.of(context).soft,
              ),
            ),
          if (buttons.isNotEmpty) ...[
            const SizedBox(height: 12),
            Opacity(
              opacity: widget.isBusy ? 0.5 : 1,
              child: Row(spacing: 10, children: buttons),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tag() => switch (proposal.state) {
    'open' => Tag(
      isMove ? 'Move this event?' : 'Delete this event?',
      icon: Icons.help,
    ),
    'doing' => Tag(
      isMove ? 'Moving the event' : 'Deleting the event',
      icon: Icons.hourglass_empty,
      kind: TagKind.blue,
    ),
    'done' => Tag(
      isMove ? 'Moved' : 'Deleted',
      icon: Icons.check_circle,
      kind: TagKind.green,
    ),
    'undone' => const Tag('Taken back', icon: Icons.undo, kind: TagKind.blue),
    _ => Tag(isMove ? 'Not moved' : 'Not deleted', icon: Icons.event_busy),
  };

  /// When it is, and for a move also when it will be. Both in full.
  List<Widget> _times(EventChange change) {
    final style = Theme.of(context).textTheme.bodyMedium;
    final before = calendarTime(context, change.before);
    final after = change.after;
    if (after == null) return [Text(before, style: style)];
    return [
      Text('From: $before', style: style),
      Text('To: ${calendarTime(context, after)}', style: style),
    ];
  }

  /// The events that fit, when there are several.
  List<Widget> _choices() {
    final choices = found!.choices;
    if (choices.isEmpty) return const [];
    return [
      const Text('Which one?'),
      for (final event in choices) _choice(event),
    ];
  }

  /// One event that fits. A tap picks it.
  Widget _choice(FoundEvent event) {
    final text = Theme.of(context).textTheme;
    final shape = BorderRadius.circular(16);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: KevinColors.of(context).chip,
        borderRadius: shape,
        child: InkWell(
          borderRadius: shape,
          onTap: () => _pick(event),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(event.title, style: text.titleMedium),
                Text(calendarTime(context, event.times), style: text.bodySmall),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The small line: which calendar, or why it does not work.
  String _note(EventChange? change) {
    if (!_mustLook) return '${proposal.result['why'] ?? ''}';
    final problem = found!.problem;
    if (problem != null) return problem;
    if (change == null) return '';
    final others = change.isOnlyMine ? '' : '. Others see this calendar.';
    final why = proposal.result['why'];
    if (why != null) return '$why ${change.calendar}$others';
    return '${change.calendar}$others';
  }

  List<Widget> _buttons(EventChange? change) {
    final no = _button('No', widget.onDrop, primary: false);
    if (_mustLook) {
      if (change != null) {
        final yes = isMove ? 'Move it' : 'Delete it';
        return [_button(yes, () => _change(change)), no];
      }
      if (found!.choices.isNotEmpty) return [no];
      return [_button('Look again', _lookAgain), no];
    }
    if (change == null) return const [];
    switch (proposal.state) {
      case 'doing':
        return [_button('Try again', () => _change(change), primary: false)];
      case 'failed':
        return [_button('Try again', () => _change(change)), no];
      case 'done':
        return [_button('Undo', () => _undo(change), primary: false)];
    }
    return const [];
  }

  void _lookAgain() {
    pickedId = null;
    unawaited(_look());
  }

  Widget _button(String label, VoidCallback onTap, {bool primary = true}) =>
      Expanded(
        child: PushButton(label, primary: primary, onTap: onTap),
      );
}
