// What goes out when a person taps Send, and what the errand server hears.
// In a file without widget tests: those block real connections.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/act_at_once.dart';
import 'package:kevin/api.dart';
import 'package:kevin/email_proposal.dart';
import 'package:kevin/music.dart';
import 'package:kevin/proposal.dart';

const id = '3f0c6a52-8a0e-4a86-9a3b-0c9d1d0d6c12';

const newEmail = {
  'to': 'Sam',
  'subject': 'Saturday',
  'message': 'Hi Sam,\n\nCan you come at 3?  Two spaces.\n',
};
const reply = {
  'sender': 'Dr. Lee',
  'about': 'appointment',
  'what_to_say': 'yes, Tuesday works',
};

Map<String, dynamic> person(String name, String email) => {
  'name': name,
  'email': email,
};

Map<String, dynamic> message(
  String messageId,
  Map<String, dynamic> from, {
  String verdict = 'ok',
}) => {
  'id': messageId,
  'from': from,
  'subject': 'Your appointment',
  'body_text': 'Does Tuesday work?',
  'kevin': {'verdict': verdict},
};

final lee = person('Dr. Lee', 'lee@clinic.example');
final me = person('Ann', 'Ann@home.example');

void main() {
  late HttpServer server;
  late Api api;
  late List<(String, String, dynamic)> calls;
  late List<Map<String, dynamic>> contacts;
  late List<Map<String, dynamic>> messages;
  late List<String> foundThreads;
  late String threadAccount;
  late Map<String, dynamic> content;
  var kind = 'email_new';
  var state = 'open';
  var claimStatus = 200;
  var sendStatus = 200;
  String? sendAnswer;
  var breaksOffWhenSending = false;
  String? sentKey;

  dynamic answerTo(HttpRequest request, dynamic body) {
    switch (request.uri.path) {
      case '/api/auth/refresh':
        return {'token': 't'};
      case '/v1/accounts':
        return {
          'accounts': [
            {'id': 'a0', 'email': 'old@home.example', 'status': 'offline'},
            {'id': 'a1', 'email': 'ann@home.example', 'status': 'connected'},
          ],
        };
      case '/v1/contacts':
        return {'contacts': contacts};
      case '/v1/search':
        return {
          'hits': [
            for (final thread in foundThreads)
              {
                'ref': {
                  'message_id': 'm1',
                  'thread_id': thread,
                  'subject': 'Your appointment',
                  'from': lee,
                  'date': '2026-12-20T10:00:00Z',
                },
                'snippet': '',
              },
          ],
        };
      case '/v1/threads/t1':
        return {'id': 't1', 'account_id': threadAccount, 'messages': messages};
      case '/v1/kevin/write':
        return {'text': 'Yes, Tuesday works.\u202e'};
      case '/v1/send':
        sentKey = request.headers.value('Idempotency-Key');
        request.response.statusCode = sendStatus;
        return {'message_id': 'm9', 'error': 'The mail server refused it.'};
      case '/api/proposals/$id':
        if (body != null) {
          request.response.statusCode = claimStatus;
          if (claimStatus == 200) state = body['state'] as String;
        }
        return {'id': id, 'kind': kind, 'state': state, 'content': content};
    }
    return {};
  }

  Future<void> answer(HttpRequest request) async {
    final text = await utf8.decodeStream(request);
    final body = text.isEmpty ? null : jsonDecode(text);
    calls.add((request.method, '${request.uri}', body));
    if (request.uri.path == '/v1/send' && breaksOffWhenSending) {
      final line = await request.response.detachSocket(writeHeaders: false);
      line.destroy();
      return;
    }
    var words = jsonEncode(answerTo(request, body));
    if (request.uri.path == '/v1/send') words = sendAnswer ?? words;
    request.response.write(words);
    await request.response.close();
  }

  setUp(() async {
    calls = [];
    kind = 'email_new';
    content = newEmail;
    state = 'open';
    claimStatus = 200;
    sendStatus = 200;
    sendAnswer = null;
    breaksOffWhenSending = false;
    sentKey = null;
    contacts = [person('Sam Lee', 'sam@example.com')];
    messages = [message('m1', lee), message('m2', me)];
    foundThreads = ['t1'];
    threadAccount = 'a1';
    emailDrafts.clear();
    phoneLocked = () async => false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(answer);
    final address = 'http://127.0.0.1:${server.port}';
    api = Api(
      address,
      refreshCookie: 'refreshToken=x',
      errands: address,
      mail: address,
    );
  });
  tearDown(() => server.close(force: true));

  List<dynamic> sent() => [
    for (final call in calls)
      if (call.$2 == '/v1/send') call.$3,
  ];

  List<dynamic> reports() => [
    for (final call in calls)
      if (call.$1 == 'POST' && call.$2 == '/api/proposals/$id') call.$3,
  ];

  Future<EmailDraft> prepare() async =>
      (await prepareEmail(api, await api.proposal(id))).draft!;

  Future<void> send(EmailDraft draft) async =>
      sendEmail(api, await api.proposal(id), draft);

  Matcher refusal(String words) =>
      throwsA(isA<CannotSend>().having((x) => x.why, 'why', contains(words)));

  void useReply() {
    kind = 'email_reply';
    content = reply;
  }

  test('a new answer never sends an email by itself', () async {
    for (final each in ['email_new', 'email_reply']) {
      kind = each;
      await actAtOnce(api, [id]);
    }
    expect(sent(), isEmpty);
    expect(state, 'open');
  });

  test('getting an email ready sends nothing', () async {
    final draft = await prepare();
    expect(draft.to.text, 'sam@example.com');
    expect(draft.toName, 'Sam Lee');
    expect(sent(), isEmpty);
    expect(state, 'open');
  });

  test('what goes out is what the card shows, letter for letter', () async {
    final draft = await prepare();
    draft.message.text = 'Hi!\n\n  Änderung 👩‍👧 "3 p.m."  \n';
    draft.subject.text = ' Saturday? ';
    draft.to.text = 'other@example.com';
    await send(draft);
    expect(sent(), [
      {
        'account_id': 'a1',
        'to': [person('', 'other@example.com')],
        'subject': ' Saturday? ',
        'body_text': 'Hi!\n\n  Änderung 👩‍👧 "3 p.m."  \n',
      },
    ]);
    expect(sentKey, id);
    expect(state, 'done');
    expect(reports().last['result'], {'to': 'other@example.com'});
  });

  test('a change after the tap does not go out', () async {
    final draft = await prepare();
    final sending = send(draft);
    await Future<void>.delayed(Duration.zero);
    while (!draft.isSending) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    draft.message.text = 'Too late';
    await sending;
    expect(sent().single['body_text'], newEmail['message']);
  });

  group('the answer of Kevin Email', () {
    for (final status in [400, 403, 413, 502, 503]) {
      test('$status means not sent, and Send works again', () async {
        sendStatus = status;
        final draft = await prepare();
        await send(draft);
        expect((state, draft.outcome), ('failed', 'failed'));
        expect(reports().last['result']['why'], 'The mail server refused it.');

        sendStatus = 200;
        await send(draft);
        expect((state, draft.outcome), ('done', 'done'));
      });
    }

    for (final status in [404, 409, 422, 500, 504]) {
      test('$status leaves it unclear', () async {
        sendStatus = status;
        final draft = await prepare();
        await send(draft);
        expect((state, draft.outcome), ('unclear', 'unclear'));
      });
    }

    test('a web page in place of an answer proves nothing', () async {
      sendAnswer = '<html>Bad gateway</html>';
      for (final status in [200, 502, 503]) {
        emailDrafts.clear();
        state = 'open';
        sendStatus = status;
        final draft = await prepare();
        await send(draft);
        expect((state, draft.outcome), ('unclear', 'unclear'));
      }
    });

    test('a broken line sends once and leaves it unclear', () async {
      breaksOffWhenSending = true;
      final draft = await prepare();
      await send(draft);
      expect(sent(), hasLength(1));
      expect((state, draft.outcome), ('unclear', 'unclear'));
    });
  });

  test('two fast taps send once', () async {
    final draft = await prepare();
    await Future.wait([send(draft), send(draft)]);
    expect(sent(), hasLength(1));
  });

  test('without the yes of the errand server nothing goes out', () async {
    final draft = await prepare();
    claimStatus = 409;
    await expectLater(send(draft), throwsA(isA<ApiError>()));
    expect(sent(), isEmpty);
    expect((draft.outcome, draft.isSending), (null, false));
  });

  test('no whole address or no words: nothing goes out', () async {
    final draft = await prepare();
    for (final wrong in ['', 'Sam', 'a@b.example, c@d.example', 'a@b']) {
      draft.to.text = wrong;
      await expectLater(send(draft), refusal('address'));
    }
    draft.to.text = 'sam@example.com';
    draft.message.text = ' \n';
    await expectLater(send(draft), refusal('empty'));
    expect(sent(), isEmpty);
    expect(state, 'open');
  });

  group('who gets it', () {
    test('a name that fits two people asks', () async {
      contacts.add(person('Samantha Ray', 'ray@example.com'));
      final draft = await prepare();
      expect(draft.to.text, '');
      expect(draft.toChoices.map((one) => one.address), [
        'sam@example.com',
        'ray@example.com',
      ]);
    });

    test('a name that nobody has leaves To empty', () async {
      contacts = [person('Ben', 'ben@example.com')];
      final draft = await prepare();
      expect((draft.to.text, draft.toChoices.length), ('', 0));
    });

    test('a whole address stays, also when it is no contact', () async {
      content = {...newEmail, 'to': 'new@example.com'};
      final draft = await prepare();
      expect((draft.to.text, draft.contact), ('new@example.com', null));
    });
  });

  group('a reply', () {
    setUp(useReply);

    test('answers the newest email of the other person', () async {
      final draft = await prepare();
      expect(draft.to.text, 'lee@clinic.example');
      expect(draft.message.text, 'Yes, Tuesday works.');
      await send(draft);
      expect(sent(), [
        {
          'account_id': 'a1',
          'to': [lee],
          'subject': 'Re: Your appointment',
          'body_text': 'Yes, Tuesday works.',
          'in_reply_to': 'm1',
        },
      ]);
      final asked = calls.firstWhere((call) => call.$2 == '/v1/kevin/write');
      expect(asked.$3, {
        'instruction': 'write',
        'prompt': 'yes, Tuesday works',
        'thread_id': 't1',
      });
    });

    test('looks only for what was said', () async {
      content = {...reply, 'about': ''};
      await prepare();
      final searches = calls.where((call) => call.$2.startsWith('/v1/search'));
      expect(searches.single.$2, '/v1/search?from=Dr.+Lee');
    });

    test('asks when several conversations fit', () async {
      foundThreads = ['t1', 't2', 't1'];
      final ready = await prepareEmail(api, await api.proposal(id));
      expect(ready.draft, null);
      expect(ready.threads.map((thread) => thread.id), ['t1', 't2']);
      final picked = await prepareEmail(
        api,
        await api.proposal(id),
        pickedThreadId: 't1',
      );
      expect(picked.draft!.answers!.id, 'm1');
    });

    test('says when there is no such email', () async {
      foundThreads = [];
      await expectLater(prepare(), refusal("can't find"));
      foundThreads = ['t1'];
      messages = [message('m2', me)];
      await expectLater(prepare(), refusal("can't find"));
    });

    test('never goes out from a mailbox that the card cannot show', () async {
      threadAccount = 'a0';
      await expectLater(prepare(), refusal('not connected'));
      expect(calls.where((call) => call.$2 == '/v1/kevin/write'), isEmpty);
    });

    test('knows an own address of a mailbox that is not connected', () async {
      messages.add(message('m3', person('Ann', 'old@home.example')));
      final draft = await prepare();
      expect(draft.answers!.id, 'm1');
      expect(draft.connected.map((account) => account.id), ['a1']);
    });

    test('does not answer spam or phishing', () async {
      for (final verdict in ['spam', 'phishing']) {
        messages = [message('m1', lee, verdict: verdict)];
        await expectLater(prepare(), refusal('unsafe'));
      }
      expect(calls.where((call) => call.$2 == '/v1/kevin/write'), isEmpty);
    });

    test('stops once when a newer email came', () async {
      final draft = await prepare();
      messages.add(message('m3', lee));
      await expectLater(send(draft), refusal('newer'));
      expect(sent(), isEmpty);
      expect(state, 'open');
      expect(draft.answers!.id, 'm3');

      await send(draft);
      expect(sent().single['in_reply_to'], 'm3');
    });
  });

  test('a subject keeps its Re:', () {
    expect(replySubject('RE: Hello'), 'RE: Hello');
    expect(replySubject('Report'), 'Re: Report');
  });

  test('both kinds are known, and are no event', () {
    for (final each in ['email_new', 'email_reply']) {
      final proposal = Proposal.from({
        'id': id,
        'kind': each,
        'state': 'open',
        'content': const <String, dynamic>{},
      })!;
      expect((proposal.canShow, proposal.isEventChange), (true, false));
    }
  });
}
