// After a new answer: does at once what only this person will see.
import 'api.dart';
import 'event_changes.dart';
import 'music.dart';
import 'proposal.dart';
import 'proposal_actions.dart';

/// The proposals that [actAtOnce] still looks at.
final actingAtOnce = <String>{};

/// Does each one that needs no yes. The rest stays open, and its card asks. An
/// email always stays open.
/// Never throws: the card shows the state.
Future<void> actAtOnce(Api api, List<String> ids) async {
  actingAtOnce.addAll(ids);
  for (final id in ids) {
    try {
      final proposal = await api.proposal(id);
      if (proposal.state != 'open') continue;
      if (proposal.kind == 'event_add') await _addAtOnce(api, proposal);
      if (proposal.isEventChange) await _changeAtOnce(api, proposal);
    } catch (_) {
      // The card asks, or offers another try.
    } finally {
      actingAtOnce.remove(id);
      proposalChanges.value++;
    }
  }
}

Future<void> _addAtOnce(Api api, Proposal proposal) async {
  final calendar = await findTargetCalendar(api);
  if (!calendar.isOnlyMine || await phoneLocked()) return;
  await addEvent(api, proposal, calendar);
}

Future<void> _changeAtOnce(Api api, Proposal proposal) async {
  final found = await lookUpEvent(api, proposal);
  final change = found.change;
  if (await phoneLocked()) return;
  if (found.problem != null) {
    await api.moveProposal(proposal.id, 'doing');
    return failProposal(api, proposal, {'why': found.problem});
  }
  // With several that fit, or a calendar that others see, the card asks.
  if (change == null || !change.isOnlyMine) return;
  await changeEvent(api, proposal, change);
}
