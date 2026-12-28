// The card of an email: what it shows, and what a tap does.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/email_proposal.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:kevin/music.dart';
import 'package:kevin/proposal.dart';
import 'package:kevin/proposal_card.dart';
import 'package:material_ui/material_ui.dart';

import 'proposal_card_test.dart' show ProposalApi, id, settle;

const maybeSent = 'This may have been sent. Look in Sent.';

class EmailApi extends ProposalApi {
  EmailApi() {
    kind = 'email_new';
    content = const {
      'to': 'Sam',
      'subject': 'Saturday',
      'message': 'Can you come at 3?',
    };
  }

  final emails = <dynamic>[];
  final people = [
    {'name': 'Sam Lee', 'email': 'sam@example.com'},
  ];
  bool breaksOff = false, serverIsAway = false;
  ApiError? refusal;

  /// When set, sending waits for it.
  Completer<void>? sendGate;

  @override
  Future<Proposal> proposal(String id) async {
    if (serverIsAway) throw const SocketException('Away.');
    return super.proposal(id);
  }

  @override
  Future<Proposal> moveProposal(
    String id,
    String state, {
    Map<String, dynamic>? result,
  }) async {
    if (serverIsAway) throw const SocketException('Away.');
    return super.moveProposal(id, state, result: result);
  }

  @override
  Future<dynamic> mail(
    String method,
    String path, {
    Object? body,
    String? idempotencyKey,
  }) async {
    if (path.startsWith('/v1/search')) return {'hits': _hits};
    switch (path) {
      case '/v1/accounts':
        return {
          'accounts': [
            {'id': 'a1', 'email': 'ann@home.example', 'status': 'connected'},
          ],
        };
      case '/v1/contacts':
        return {'contacts': people};
      case '/v1/send':
        emails.add(body);
        await sendGate?.future;
        if (breaksOff) {
          serverIsAway = true;
          throw const SocketException('Broken off.');
        }
        if (refusal != null) throw refusal!;
        return {'message_id': 'm9'};
      case '/v1/kevin/write':
        return {'text': 'Yes, Tuesday works.'};
    }
    return {
      'id': 't1',
      'account_id': 'a1',
      'messages': [
        {
          'id': 'm1',
          'from': {'name': 'Dr. Lee', 'email': 'lee@clinic.example'},
          'subject': 'Your appointment',
          'body_text': 'Does Tuesday work?',
          'kevin': {'verdict': 'ok'},
        },
      ],
    };
  }

  static const _hits = [
    {
      'ref': {
        'thread_id': 't1',
        'subject': 'Your appointment',
        'from': {'name': 'Dr. Lee', 'email': 'lee@clinic.example'},
        'date': '2026-12-20T10:00:00Z',
      },
    },
    {
      'ref': {
        'thread_id': 't2',
        'subject': 'Your bill',
        'from': {'name': 'Dr. Lee', 'email': 'lee@clinic.example'},
        'date': '2026-12-10T10:00:00Z',
      },
    },
  ];
}

void main() {
  setUp(() {
    KevinAvatar.live = false;
    phoneLocked = () async => false;
    emailDrafts.clear();
  });

  Future<void> show(WidgetTester tester, EmailApi api, {int cards = 1}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: KevinApp.theme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [for (var i = 0; i < cards; i++) ProposalCard(api, id)],
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String words) async {
    await tester.ensureVisible(find.text(words).first);
    await tester.tap(find.text(words).first);
    await settle(tester);
  }

  testWidgets('it shows all of it and waits for a tap', (tester) async {
    final api = EmailApi();
    await show(tester, api);
    expect(find.text('Send this email?'), findsOneWidget);
    expect(find.text('From: ann@home.example'), findsOneWidget);
    expect(find.text('To Sam Lee'), findsOneWidget);
    expect(find.text('sam@example.com'), findsOneWidget);
    expect(find.text('Saturday'), findsOneWidget);
    expect(find.text('Can you come at 3?'), findsOneWidget);
    expect(find.text("A sent email can't be taken back."), findsOneWidget);
    expect((api.emails.length, api.state), (0, 'open'));
  });

  testWidgets('Send sends the edited words', (tester) async {
    final api = EmailApi();
    await show(tester, api);
    await tester.enterText(find.byType(TextField).last, 'At 4, please.');
    await tap(tester, 'Send');
    expect(api.emails.single['body_text'], 'At 4, please.');
    expect(find.text('Sent to sam@example.com'), findsOneWidget);
    expect(find.text('Send'), findsNothing);
  });

  testWidgets('two cards show the same words', (tester) async {
    final api = EmailApi();
    await show(tester, api, cards: 2);
    await tester.enterText(find.text('Can you come at 3?').first, 'At 4.');
    await tester.pump();
    expect(find.text('At 4.'), findsNWidgets(2));
  });

  testWidgets('two fast taps send once', (tester) async {
    final api = EmailApi()..sendGate = Completer();
    await show(tester, api);
    await tester.ensureVisible(find.text('Send'));
    await tester.tap(find.text('Send'));
    await tester.tap(find.text('Send'), warnIfMissed: false);
    await settle(tester);
    expect(find.text('Sending'), findsOneWidget);
    expect(find.text(maybeSent), findsNothing);
    api.sendGate!.complete();
    await settle(tester);
    expect(api.emails, hasLength(1));
  });

  testWidgets('No drops it', (tester) async {
    final api = EmailApi();
    await show(tester, api);
    await tap(tester, 'No');
    expect((api.state, api.emails.length), ('dropped', 0));
    expect(find.text('Not sent'), findsOneWidget);
  });

  testWidgets('nothing goes out from a locked phone', (tester) async {
    phoneLocked = () async => true;
    final api = EmailApi();
    await show(tester, api);
    await tap(tester, 'Send');
    expect((api.emails.length, api.state), (0, 'open'));
  });

  testWidgets('a refusal keeps the words for another try', (tester) async {
    final api = EmailApi()..refusal = ApiError(502, 'Refused.');
    await show(tester, api);
    await tester.enterText(find.byType(TextField).last, 'My words');
    await tap(tester, 'Send');
    expect(find.text('Not sent. Refused.'), findsOneWidget);
    expect(find.text('My words'), findsOneWidget);
    api.refusal = null;
    await tap(tester, 'Send');
    expect(api.state, 'done');
  });

  testWidgets('with no line at all, Send is gone', (tester) async {
    final api = EmailApi()..breaksOff = true;
    await show(tester, api);
    await tap(tester, 'Send');
    expect(find.text(maybeSent), findsOneWidget);
    expect(find.text('Send'), findsNothing);
    expect(api.emails, hasLength(1));
  });

  testWidgets('one that was found half done has no Send', (tester) async {
    final api = EmailApi()
      ..state = 'doing'
      ..result = const {'to': 'sam@example.com'};
    await show(tester, api);
    expect(find.text(maybeSent), findsOneWidget);
    expect(find.text('Send'), findsNothing);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('a name that fits two people asks', (tester) async {
    final api = EmailApi();
    api.people.add({'name': 'Sam Ray', 'email': 'ray@example.com'});
    await show(tester, api);
    await tap(tester, 'Sam Ray');
    expect(find.text('To Sam Ray'), findsOneWidget);
    expect(find.text('Sam Lee'), findsNothing);
    await tap(tester, 'Send');
    expect(api.emails.single['to'], [
      {'name': 'Sam Ray', 'email': 'ray@example.com'},
    ]);
  });

  testWidgets('a reply shows the email it answers', (tester) async {
    final api = EmailApi()
      ..kind = 'email_reply'
      ..content = const {
        'sender': 'Dr. Lee',
        'about': '',
        'what_to_say': 'yes',
      };
    await show(tester, api);
    expect(find.text('Which one?'), findsOneWidget);
    await tap(tester, 'Your appointment');
    expect(find.text('Send this reply?'), findsOneWidget);
    expect(find.text('Does Tuesday work?'), findsOneWidget);
    expect(find.text('Yes, Tuesday works.'), findsOneWidget);
    expect(find.text('This address is not in your contacts.'), findsOneWidget);
    expect(api.emails, isEmpty);
  });
}
