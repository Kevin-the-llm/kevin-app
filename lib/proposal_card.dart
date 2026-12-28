// The card of something Kevin wants to do: what it is, and Yes, No or Undo.
//
// Its words come from the server's record and this file, never from the chat.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'look.dart';
import 'music.dart';
import 'proposal.dart';
import 'proposal_actions.dart';

class ProposalCard extends StatefulWidget {
  const ProposalCard(this.api, this.id, {super.key, this.onPeach = false});
  final Api api;
  final String id;
  final bool onPeach;

  @override
  State<ProposalCard> createState() => _ProposalCardState();
}

class _ProposalCardState extends State<ProposalCard> {
  /// Null while it loads, and when the server does not have it.
  Proposal? proposal;

  /// Where an open one would go. Null when the calendar did not answer.
  TargetCalendar? target;

  /// True while an action runs: a second tap then does nothing.
  bool busy = false;

  /// Goes up with each load, so a late answer cannot change a newer one.
  int _loads = 0;

  @override
  void initState() {
    super.initState();
    proposalChanges.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    proposalChanges.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final thisLoad = ++_loads;
    final Proposal found;
    try {
      found = await widget.api.proposal(widget.id);
    } catch (_) {
      // No network or no such proposal: the card keeps what it shows.
      return;
    }
    final isOpen = found.state == 'open';
    // Kevin may be about to do it. Do not ask before that is known.
    if (isOpen && actingAtOnce.contains(found.id)) return;
    final foundTarget = isOpen ? await _findTarget() : null;
    if (!mounted || thisLoad != _loads) return;
    setState(() {
      proposal = found;
      target = foundTarget;
    });
  }

  Future<TargetCalendar?> _findTarget() async {
    try {
      return await findTargetCalendar(widget.api);
    } catch (_) {
      return null;
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (await phoneLocked()) {
        _say('Unlock your phone first.');
        return;
      }
      await action();
    } on ApiError catch (problem) {
      // A 409: another phone was first, or the first try may still run.
      _say(
        problem.status == 409
            ? 'This changed a moment ago. Look again in two minutes.'
            : 'That did not work. Try again.',
      );
    } catch (_) {
      _say('That did not work. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
      await _load();
    }
  }

  void _say(String words) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(words)));
  }

  /// Adds it to the calendar that the card named.
  void _add(Proposal shown, TargetCalendar calendar) =>
      _act(() => addEvent(widget.api, shown, calendar));

  void _tryAgain(Proposal shown) => _act(() async {
    final calendar = await findTargetCalendar(widget.api);
    await addEvent(widget.api, shown, calendar);
  });

  void _drop() => _act(() async {
    await widget.api.moveProposal(widget.id, 'dropped');
    proposalChanges.value++;
  });

  void _undo(Proposal shown) => _act(() => undoAddEvent(widget.api, shown));

  @override
  Widget build(BuildContext context) {
    final shown = proposal;
    if (shown == null || !shown.canShow) return const SizedBox.shrink();
    final k = KevinColors.of(context);
    final text = Theme.of(context).textTheme;
    final place = '${shown.content['location'] ?? ''}';
    final note = _note(shown);
    final buttons = _buttons(shown);
    return SoftCard(
      onPeach: widget.onPeach,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _tag(shown),
          const SizedBox(height: 8),
          Text('${shown.content['title']}', style: text.titleMedium),
          const SizedBox(height: 3),
          Text(eventTime(context, shown.content), style: text.bodyMedium),
          if (place.isNotEmpty) Text(place, style: text.bodyMedium),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(note, style: text.bodySmall?.copyWith(color: k.soft)),
          ],
          if (buttons.isNotEmpty) ...[
            const SizedBox(height: 12),
            Opacity(
              opacity: busy ? 0.5 : 1,
              child: Row(spacing: 10, children: buttons),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tag(Proposal shown) => switch (shown.state) {
    'open' => const Tag('Add to your calendar?', icon: Icons.help),
    'doing' => const Tag(
      'Adding to your calendar',
      icon: Icons.hourglass_empty,
      kind: TagKind.blue,
    ),
    'done' => Tag(
      'Added to ${shown.result['calendar']}',
      icon: Icons.check_circle,
      kind: TagKind.green,
    ),
    'undone' => const Tag('Taken back', icon: Icons.undo, kind: TagKind.blue),
    _ => const Tag('Not added', icon: Icons.event_busy),
  };

  /// The small line: which calendar, or why it did not work.
  String _note(Proposal shown) {
    if (shown.state == 'failed') return '${shown.result['why'] ?? ''}';
    if (shown.state != 'open') return '';
    final calendar = target;
    if (calendar == null) return 'The app cannot reach your calendar now.';
    if (calendar.isOnlyMine) return calendar.name;
    return '${calendar.name}. Others see this calendar.';
  }

  List<Widget> _buttons(Proposal shown) {
    final calendar = target;
    final no = _button('No', _drop, primary: false);
    switch (shown.state) {
      case 'open':
        // Nothing is added before the card can say which calendar it is.
        if (calendar == null) return [_button('Look again', _lookAgain), no];
        return [_button('Add it', () => _add(shown, calendar)), no];
      case 'doing':
        return [_button('Try again', () => _tryAgain(shown), primary: false)];
      case 'failed':
        return [_button('Try again', () => _tryAgain(shown)), no];
      case 'done':
        return [_button('Undo', () => _undo(shown), primary: false)];
    }
    return const [];
  }

  /// [_act] loads the card again after it.
  void _lookAgain() => _act(() async {});

  Widget _button(String label, VoidCallback onTap, {bool primary = true}) =>
      Expanded(
        child: PushButton(label, primary: primary, onTap: onTap),
      );
}

/// The day and the time of an event: "Tue, Jan 5, 3:00 PM to 4:00 PM".
String eventTime(BuildContext context, Map<String, dynamic> content) {
  final start = '${content['start']}';
  final end = content['end'] as String?;
  final isAllDay = content['all_day'] == true;
  final first = isAllDay
      ? '${_day(context, start)}, all day'
      : '${_day(context, start)}, ${_time(context, start)}';
  if (end == null || end == start) return first;
  if (isAllDay) {
    return '${_day(context, start)} to ${_day(context, end)}, all day';
  }
  final endsSameDay = end.substring(0, 10) == start.substring(0, 10);
  if (endsSameDay) return '$first to ${_time(context, end)}';
  return '$first to ${_day(context, end)}, ${_time(context, end)}';
}

/// The day of a clock time, such as "Tue, Jan 5".
String _day(BuildContext context, String clockTime) =>
    MaterialLocalizations.of(context)
        .formatMediumDate(DateTime.parse(clockTime));

String _time(BuildContext context, String clockTime) =>
    // Read as UTC, so the phone's own clock change cannot move the hour.
    phoneTime(context, TimeOfDay.fromDateTime(DateTime.parse('${clockTime}Z')));
