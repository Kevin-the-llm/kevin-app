// An email that Kevin wrote and this person may send, with their own login in
// Kevin Email. Nothing here runs without a tap on Send.
import 'package:flutter/widgets.dart';

import 'api.dart';
import 'event_changes.dart';
import 'proposal.dart';

/// Why an email cannot be prepared or sent, in words for the person.
class CannotSend implements Exception {
  const CannotSend(this.why);
  final String why;
}

/// Somebody's name and address.
class MailPerson {
  const MailPerson(this.name, this.address);
  final String name;
  final String address;

  static MailPerson from(dynamic json) => MailPerson(
    withoutDirectionMarks('${json['name'] ?? ''}'),
    '${json['email']}',
  );

  bool hasAddress(String other) =>
      address.toLowerCase() == other.trim().toLowerCase();
}

/// One of the person's own mailboxes.
class MailAccount {
  const MailAccount(this.id, this.address, {required this.isConnected});
  final String id;
  final String address;
  final bool isConnected;
}

/// An email that a reply answers.
class AnsweredEmail {
  const AnsweredEmail({
    required this.id,
    required this.threadId,
    required this.from,
    required this.subject,
    required this.text,
  });
  final String id;
  final String threadId;
  final MailPerson from;
  final String subject;
  final String text;
}

/// A conversation that may be the one to answer.
class FoundThread {
  const FoundThread(this.id, this.from, this.subject, this.date);
  final String id;
  final MailPerson from;
  final String subject;
  final DateTime date;
}

/// The email as the card shows it. The fields are in here, so two cards of one
/// email show the same words, and what they show is what goes out.
class EmailDraft {
  EmailDraft({
    required this.accounts,
    required this.accountId,
    required this.contacts,
    required String to,
    required String subject,
    required String message,
    this.toChoices = const [],
    this.answers,
  }) : to = TextEditingController(text: to),
       subject = TextEditingController(text: subject),
       message = TextEditingController(text: message);

  /// All of the person's mailboxes, also those that cannot send now.
  final List<MailAccount> accounts;
  String accountId;
  final List<MailPerson> contacts;
  final TextEditingController to;
  final TextEditingController subject;
  final TextEditingController message;

  /// The people that fit the name Kevin was given, when there are several.
  final List<MailPerson> toChoices;

  /// Null for a new email.
  AnsweredEmail? answers;

  /// True from the tap on Send until the answer is known.
  bool isSending = false;

  /// What became of it here: "done", "failed" or "unclear". The errand server
  /// may not have heard it when the line broke.
  String? outcome;

  /// The mailboxes that can send it.
  List<MailAccount> get connected => connectedOnes(accounts);

  /// The contact with the address that is in To now.
  MailPerson? get contact {
    for (final person in contacts) {
      if (person.hasAddress(to.text)) return person;
    }
    return null;
  }

  /// The name that belongs to the address in To. Empty when unknown.
  String get toName {
    final sender = answers?.from;
    if (sender != null && sender.hasAddress(to.text)) return sender.name;
    return contact?.name ?? '';
  }

  /// What POST /v1/send gets: exactly the text in the fields.
  Map<String, dynamic> toJson() => {
    'account_id': accountId,
    'to': [
      {'name': toName, 'email': to.text.trim()},
    ],
    'subject': subject.text,
    'body_text': message.text,
    if (answers != null) 'in_reply_to': answers!.id,
  };
}

/// The email is ready, or the person must first pick a conversation.
class EmailPreparation {
  const EmailPreparation({this.draft, this.threads = const []});
  final EmailDraft? draft;
  final List<FoundThread> threads;
}

/// The emails that are ready, by proposal. They stay while the app runs, so
/// what the person changed is not lost when the card scrolls away.
final emailDrafts = <String, EmailDraft>{};

const _mostThreads = 5;
const _cannotFind = "I can't find that email.";

final _address = RegExp(r'^[^\s@<>,;"]+@[^\s@<>,;"]+\.[^\s@<>,;"]+$');

/// True for one whole address without letters that cannot be seen.
bool isAddress(String text) =>
    _address.hasMatch(text) && withoutDirectionMarks(text) == text;

/// Gets the email ready to look at. Sends nothing.
Future<EmailPreparation> prepareEmail(
  Api api,
  Proposal proposal, {
  String? pickedThreadId,
}) async {
  final known = emailDrafts[proposal.id];
  if (known != null) return EmailPreparation(draft: known);
  if (proposal.kind == 'email_new') {
    return _ready(proposal, await _newEmail(api, proposal.content));
  }
  var threadId = pickedThreadId;
  if (threadId == null) {
    final threads = await _findThreads(api, proposal.content);
    if (threads.isEmpty) throw const CannotSend(_cannotFind);
    if (threads.length > 1) return EmailPreparation(threads: threads);
    threadId = threads.first.id;
  }
  final whatToSay = '${proposal.content['what_to_say']}';
  return _ready(proposal, await _reply(api, threadId, whatToSay));
}

/// Two cards can get the same email ready at once: both then use the first.
EmailPreparation _ready(Proposal proposal, EmailDraft draft) =>
    EmailPreparation(draft: emailDrafts.putIfAbsent(proposal.id, () => draft));

Future<EmailDraft> _newEmail(Api api, Map<String, dynamic> content) async {
  final accounts = await _readAccounts(api);
  final connected = connectedOnes(accounts);
  if (connected.isEmpty) {
    throw const CannotSend('No mailbox is connected in Kevin Email.');
  }
  final contacts = await _readContacts(api);
  final wanted = '${content['to'] ?? ''}'.trim();
  final fitting = isAddress(wanted)
      ? [MailPerson('', wanted)]
      : findPeople(contacts, wanted);
  return EmailDraft(
    accounts: accounts,
    accountId: connected.first.id,
    contacts: contacts,
    to: fitting.length == 1 ? fitting.first.address : '',
    toChoices: fitting.length > 1 ? fitting : const [],
    subject: '${content['subject'] ?? ''}',
    message: '${content['message'] ?? ''}',
  );
}

Future<EmailDraft> _reply(Api api, String threadId, String whatToSay) async {
  final accounts = await _readAccounts(api);
  final thread = await _readThread(api, threadId);
  final accountId = '${thread['account_id']}';
  // The card must be able to say where the reply goes out from.
  if (!connectedOnes(accounts).any((account) => account.id == accountId)) {
    throw const CannotSend(
      'The mailbox of that email is not connected in Kevin Email.',
    );
  }
  final answered = newestFromOthers(thread, accounts);
  final contacts = await _readContacts(api);
  final written = await api.mail(
    'POST',
    '/v1/kevin/write',
    body: {'instruction': 'write', 'prompt': whatToSay, 'thread_id': threadId},
  );
  return EmailDraft(
    accounts: accounts,
    accountId: accountId,
    contacts: contacts,
    to: answered.from.address,
    subject: replySubject(answered.subject),
    message: withoutDirectionMarks('${written['text']}'),
    answers: answered,
  );
}

/// "Re: " before the subject, unless it is there.
String replySubject(String subject) =>
    subject.toLowerCase().startsWith('re:') ? subject : 'Re: $subject';

Future<List<MailAccount>> _readAccounts(Api api) async {
  final answer = await api.mail('GET', '/v1/accounts');
  final accounts = <MailAccount>[];
  for (final account in answer['accounts']) {
    accounts.add(
      MailAccount(
        '${account['id']}',
        '${account['email']}',
        isConnected: account['status'] == 'connected',
      ),
    );
  }
  return accounts;
}

/// The mailboxes of [accounts] that can send now.
List<MailAccount> connectedOnes(List<MailAccount> accounts) =>
    accounts.where((account) => account.isConnected).toList();

Future<List<MailPerson>> _readContacts(Api api) async {
  final answer = await api.mail('GET', '/v1/contacts');
  final contacts = <MailPerson>[];
  for (final person in answer['contacts']) {
    contacts.add(MailPerson.from(person));
  }
  return contacts;
}

/// The contacts whose name or address has each word of [wanted].
List<MailPerson> findPeople(List<MailPerson> contacts, String wanted) {
  if (wanted.isEmpty) return const [];
  final fitting = <MailPerson>[];
  for (final person in contacts) {
    if (hasEveryWord('${person.name} ${person.address}', wanted)) {
      fitting.add(person);
    }
  }
  return fitting;
}

/// The newest conversations that fit what Kevin was told.
Future<List<FoundThread>> _findThreads(
  Api api,
  Map<String, dynamic> content,
) async {
  final about = '${content['about'] ?? ''}';
  final sender = '${content['sender'] ?? ''}';
  final search = Uri(
    path: '/v1/search',
    queryParameters: {
      if (about.isNotEmpty) 'q': about,
      if (sender.isNotEmpty) 'from': sender,
    },
  );
  final answer = await api.mail('GET', '$search');
  final threadsById = <String, FoundThread>{};
  for (final hit in answer['hits']) {
    final found = hit['ref'];
    final id = '${found['thread_id']}';
    if (threadsById.length == _mostThreads) break;
    threadsById.putIfAbsent(
      id,
      () => FoundThread(
        id,
        MailPerson.from(found['from']),
        withoutDirectionMarks('${found['subject']}'),
        DateTime.parse('${found['date']}').toLocal(),
      ),
    );
  }
  return threadsById.values.toList();
}

Future<Map<String, dynamic>> _readThread(Api api, String threadId) async {
  final id = Uri.encodeComponent(threadId);
  final thread = await api.mail('GET', '/v1/threads/$id');
  return thread as Map<String, dynamic>;
}

/// The newest email of [thread] that is not the person's own.
AnsweredEmail newestFromOthers(
  Map<String, dynamic> thread,
  List<MailAccount> accounts,
) {
  final ownAddresses = {
    for (final account in accounts) account.address.toLowerCase(),
  };
  final messages = thread['messages'] as List;
  for (final message in messages.reversed) {
    final from = MailPerson.from(message['from']);
    if (ownAddresses.contains(from.address.toLowerCase())) continue;
    final verdict = message['kevin']['verdict'];
    if (verdict == 'spam' || verdict == 'phishing') {
      throw const CannotSend(
        'That email looks unsafe. Kevin does not answer it.',
      );
    }
    return AnsweredEmail(
      id: '${message['id']}',
      threadId: '${thread['id']}',
      from: from,
      subject: withoutDirectionMarks('${message['subject']}'),
      text: withoutDirectionMarks('${message['body_text']}'),
    );
  }
  throw const CannotSend(_cannotFind);
}

/// Sends what the card shows, after a tap on Send. The errand server says yes
/// to one phone only, and after that nothing sends this email a second time
/// unless Kevin Email said that it did not go out.
Future<void> sendEmail(Api api, Proposal proposal, EmailDraft draft) async {
  if (draft.isSending) return;
  draft.isSending = true;
  // Taken before the first wait: the text that was there at the tap.
  final email = draft.toJson();
  final address = draft.to.text.trim();
  try {
    if (!isAddress(address)) {
      throw const CannotSend('Fill in one whole email address in To.');
    }
    if (draft.message.text.trim().isEmpty) {
      throw const CannotSend('The email is empty.');
    }
    await _checkNothingNewer(api, draft);
    await _claim(api, proposal, draft, address);
    await _sendOnce(api, proposal, draft, email, address);
  } finally {
    draft.isSending = false;
    proposalChanges.value++;
  }
}

/// Stops when the other person wrote again. The card then shows the new email.
Future<void> _checkNothingNewer(Api api, EmailDraft draft) async {
  final answered = draft.answers;
  if (answered == null) return;
  final thread = await _readThread(api, answered.threadId);
  final newest = newestFromOthers(thread, draft.accounts);
  if (newest.id == answered.id) return;
  draft.answers = newest;
  throw const CannotSend('A newer email came. Read it, then tap Send again.');
}

Future<void> _claim(
  Api api,
  Proposal proposal,
  EmailDraft draft,
  String address,
) async {
  if (draft.outcome == 'failed' && proposal.state == 'doing') {
    // The line broke before the errand server could hear that it failed.
    await api.moveProposal(proposal.id, 'failed');
  }
  await api.moveProposal(proposal.id, 'doing', result: {'to': address});
  draft.outcome = 'unclear';
  proposalChanges.value++;
}

Future<void> _sendOnce(
  Api api,
  Proposal proposal,
  EmailDraft draft,
  Map<String, dynamic> email,
  String address,
) async {
  final result = {'to': address};
  try {
    final answer = await api.mail(
      'POST',
      '/v1/send',
      body: email,
      idempotencyKey: proposal.id,
    );
    if (answer is Map && answer['message_id'] != null) draft.outcome = 'done';
  } on ApiError catch (problem) {
    if (wasNotSent(problem)) {
      draft.outcome = 'failed';
      result['why'] = problem.message;
    }
  } catch (_) {
    // No answer: it stays unclear.
  }
  try {
    await api.moveProposal(proposal.id, draft.outcome!, result: result);
  } catch (_) {
    // The card goes by the outcome above.
  }
}

/// True when the answer proves that nothing went out.
bool wasNotSent(ApiError problem) {
  if (problem.status == 502 || problem.status == 503) return problem.hasReason;
  return const {400, 401, 403, 413}.contains(problem.status);
}
