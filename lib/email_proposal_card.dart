// The card of an email that Kevin wrote. It shows all of it, and only a tap on
// Send sends it.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'choice_row.dart';
import 'email_proposal.dart';
import 'look.dart';
import 'proposal.dart';

const _maybeSent = 'This may have been sent. Look in Sent.';

class EmailProposalCard extends StatefulWidget {
  const EmailProposalCard(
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
  State<EmailProposalCard> createState() => _EmailProposalCardState();
}

class _EmailProposalCardState extends State<EmailProposalCard> {
  /// Null while the app gets the email ready.
  EmailPreparation? ready;

  /// Why it could not get ready.
  String? problem;

  bool isPreparing = false;
  bool showsAllOfAnswered = false;

  Proposal get proposal => widget.proposal;
  EmailDraft? get draft => emailDrafts[proposal.id];

  /// What became of it. This phone can know more than the errand server.
  String get state {
    final isSettled = proposal.state != 'open' && proposal.state != 'doing';
    if (isSettled) return proposal.state;
    return draft?.outcome ?? proposal.state;
  }

  bool get _canStillSend => state == 'open' || state == 'failed';

  @override
  void initState() {
    super.initState();
    if (_canStillSend) unawaited(_prepare());
  }

  @override
  void didUpdateWidget(EmailProposalCard old) {
    super.didUpdateWidget(old);
    // Another phone tried it and failed: now this one may send it.
    final isNew = draft == null && ready == null && problem == null;
    if (_canStillSend && isNew) unawaited(_prepare());
  }

  Future<void> _prepare({String? threadId}) async {
    if (isPreparing) return;
    setState(() {
      isPreparing = true;
      problem = null;
    });
    EmailPreparation? prepared;
    String? trouble;
    try {
      prepared = await prepareEmail(
        widget.api,
        proposal,
        pickedThreadId: threadId,
      );
    } on CannotSend catch (refusal) {
      trouble = refusal.why;
    } on ApiError catch (refusal) {
      trouble = refusal.hasReason ? refusal.message : _noAnswer;
    } catch (_) {
      trouble = _noAnswer;
    }
    if (!mounted) return;
    setState(() {
      isPreparing = false;
      ready = prepared;
      problem = trouble;
    });
  }

  static const _noAnswer = 'The app cannot reach Kevin Email now.';

  void _send(EmailDraft shown) =>
      unawaited(widget.act(() => sendEmail(widget.api, proposal, shown)));

  @override
  Widget build(BuildContext context) => SoftCard(
    onPeach: widget.onPeach,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _tag(),
        const SizedBox(height: 8),
        if (_isSendingNow || !_canStillSend) ..._after() else ..._before(),
      ],
    ),
  );

  bool get _isSendingNow => draft?.isSending ?? false;

  Widget _tag() {
    if (_isSendingNow) {
      return const Tag(
        'Sending',
        icon: Icons.hourglass_empty,
        kind: TagKind.blue,
      );
    }
    final isReply = proposal.kind == 'email_reply';
    return switch (state) {
      'open' => Tag(
        isReply ? 'Send this reply?' : 'Send this email?',
        icon: Icons.help,
      ),
      'doing' || 'unclear' => const Tag('Maybe sent', icon: Icons.help),
      'done' => const Tag(
        'Sent',
        icon: Icons.check_circle,
        kind: TagKind.green,
      ),
      _ => const Tag('Not sent', icon: Icons.cancel_schedule_send),
    };
  }

  /// The card once the person answered it.
  List<Widget> _after() {
    final address = proposal.result['to'];
    return [
      if (state == 'done')
        Text('Sent to $address')
      else if (address != null)
        Text('To $address'),
      if (!_isSendingNow && (state == 'doing' || state == 'unclear'))
        const Text(_maybeSent),
    ];
  }

  /// The card while the email can still be sent.
  List<Widget> _before() {
    final shown = draft;
    if (shown != null) return _email(shown);
    final threads = ready?.threads ?? const <FoundThread>[];
    if (isPreparing) return [const Text('Kevin gets the email ready...')];
    return [
      if (problem != null) Text(problem!),
      if (threads.isNotEmpty) const Text('Which one?'),
      for (final thread in threads)
        ChoiceRow(
          thread.subject,
          details: _describe(thread),
          onTap: () => unawaited(_prepare(threadId: thread.id)),
        ),
      const SizedBox(height: 12),
      _buttonRow([
        if (problem != null) _button('Look again', () => unawaited(_prepare())),
        _button('No', widget.onDrop, primary: false),
      ]),
    ];
  }

  String _describe(FoundThread thread) {
    final day = MaterialLocalizations.of(context).formatMediumDate(thread.date);
    return '${thread.from.name} ${thread.from.address}, $day'.trim();
  }

  List<Widget> _email(EmailDraft shown) {
    final answered = shown.answers;
    final why = proposal.result['why'];
    return [
      if (state == 'failed') Text('Not sent. ${why ?? ''}'),
      _from(shown),
      ListenableBuilder(
        listenable: shown.to,
        builder: (context, _) => _to(shown),
      ),
      _field(shown.subject, 'Subject'),
      _field(shown.message, 'Message', isLong: true),
      if (answered != null) ..._answered(answered),
      const SizedBox(height: 12),
      _small("A sent email can't be taken back."),
      const SizedBox(height: 8),
      _buttonRow([
        _button('Send', () => _send(shown)),
        _button('No', widget.onDrop, primary: false),
      ]),
    ];
  }

  /// The mailbox it goes out from. A choice only when there are more.
  Widget _from(EmailDraft shown) {
    final mailboxes = shown.connected;
    if (mailboxes.length == 1) {
      return Text('From: ${mailboxes.first.address}');
    }
    return DropdownButton<String>(
      value: shown.accountId,
      isExpanded: true,
      items: [
        for (final account in mailboxes)
          DropdownMenuItem(
            value: account.id,
            child: Text('From: ${account.address}'),
          ),
      ],
      // The mailbox that got the email also answers it.
      onChanged: shown.answers == null
          ? (id) => setState(() => shown.accountId = id!)
          : null,
    );
  }

  Widget _to(EmailDraft shown) {
    final address = shown.to.text.trim();
    final name = shown.toName;
    final isStranger = isAddress(address) && shown.contact == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _field(
          shown.to,
          name.isEmpty ? 'To' : 'To $name',
          keyboard: TextInputType.emailAddress,
        ),
        if (isStranger) _small('This address is not in your contacts.'),
        if (address.isEmpty)
          for (final person in shown.toChoices)
            ChoiceRow(
              person.name.isEmpty ? person.address : person.name,
              details: person.address,
              onTap: () => shown.to.text = person.address,
            ),
      ],
    );
  }

  Widget _field(
    TextEditingController words,
    String label, {
    bool isLong = false,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: TextField(
      controller: words,
      readOnly: widget.isBusy,
      minLines: 1,
      maxLines: isLong ? null : 1,
      keyboardType: isLong ? TextInputType.multiline : keyboard,
      textCapitalization: keyboard == null
          ? TextCapitalization.sentences
          : TextCapitalization.none,
      autocorrect: keyboard == null,
      decoration: InputDecoration(labelText: label),
    ),
  );

  /// The email that this one answers, as plain text.
  List<Widget> _answered(AnsweredEmail answered) => [
    const SizedBox(height: 12),
    _small('Answers ${answered.from.name} ${answered.from.address}:'),
    Text(
      answered.text,
      maxLines: showsAllOfAnswered ? null : 6,
      overflow: showsAllOfAnswered ? null : TextOverflow.ellipsis,
    ),
    TextButton(
      onPressed: () => setState(() => showsAllOfAnswered = !showsAllOfAnswered),
      child: Text(showsAllOfAnswered ? 'Show less' : 'Show all of it'),
    ),
  ];

  Widget _small(String words) => Text(
    words,
    style: Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: KevinColors.of(context).soft),
  );

  Widget _buttonRow(List<Widget> buttons) => Opacity(
    opacity: widget.isBusy ? 0.5 : 1,
    child: Row(spacing: 10, children: buttons),
  );

  Widget _button(String label, VoidCallback onTap, {bool primary = true}) =>
      Expanded(
        child: PushButton(label, primary: primary, onTap: onTap),
      );
}
