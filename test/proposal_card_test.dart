// The card of something Kevin wants to do, and when the app does it.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/act_at_once.dart';
import 'package:kevin/api.dart';
import 'package:kevin/event_time.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/look.dart';
import 'package:kevin/main.dart';
import 'package:kevin/music.dart';
import 'package:kevin/proposal.dart';
import 'package:kevin/proposal_card.dart';
import 'package:kevin/today.dart';
import 'package:kevin/voice.dart';
import 'package:material_ui/material_ui.dart';

import 'screens_test.dart' show FakeApi;
import 'voice_test.dart' show FakeVoice;

const id = '3f0c6a52-8a0e-4a86-9a3b-0c9d1d0d6c11';

const dentist = <String, dynamic>{
  'title': 'Dentist',
  'all_day': false,
  'start': '2027-01-05T15:00',
  'end': null,
  'location': 'Main Street 4',
};

/// One proposal on the server, and a calendar.
class ProposalApi extends FakeApi {
  String state = 'open';
  String kind = 'event_add';
  Map<String, dynamic> result = const {};
  Map<String, dynamic> content = dentist;
  bool calendarBreaksOff = false;
  bool isShared = false, calendarIsDown = false, isTakenByAnotherPhone = false;

  /// When set, adding the event waits for it.
  Completer<void>? addGate;
  final added = <dynamic>[];
  final deleted = <String>[];

  /// What Kevin's next answer proposes.
  List<String> nextProposals = const [];

  @override
  Future<List<Message>> messages(String chat) async {
    final all = await super.messages(chat);
    if (nextProposals.isEmpty || all.isEmpty || all.last.fromUser) return all;
    final answer = all.last;
    return [
      ...all.take(all.length - 1),
      Message(
        id: answer.id,
        fromUser: false,
        text: answer.text,
        tools: const ['errands'],
        pictures: const [],
        failed: false,
        proposals: nextProposals,
      ),
    ];
  }

  Proposal get now => Proposal(
    id: id,
    kind: kind,
    state: state,
    content: content,
    result: result,
  );

  @override
  Future<List<Proposal>> proposals() async => state == 'open' ? [now] : [];

  @override
  Future<Proposal> proposal(String id) async => now;

  @override
  Future<Proposal> moveProposal(
    String id,
    String state, {
    Map<String, dynamic>? result,
  }) async {
    if (isTakenByAnotherPhone) {
      this.state = 'done';
      this.result = {'calendar': 'Personal', 'event_id': id};
      throw ApiError(409, 'No.');
    }
    this.state = state;
    this.result = result ?? this.result;
    return now;
  }

  @override
  Future<dynamic> calendar(
    String method,
    String path, {
    Object? body,
    String? idempotencyKey,
  }) async {
    if (calendarIsDown) throw ApiError(503, 'Down.');
    if (method == 'DELETE') {
      deleted.add(path);
      return null;
    }
    switch (path) {
      case '/v1/calendars':
        return {
          'calendars': [
            {
              'id': 'c1',
              'name': 'Personal',
              'kind': 'own',
              'role': 'owner',
              'shown': true,
            },
          ],
        };
      case '/v1/settings':
        return {'time_zone': 'America/Chicago', 'event_length_minutes': 60};
      case '/v1/calendars/c1/shares':
        return {
          'shares': [
            {'role': 'owner'},
            if (isShared) {'role': 'read'},
          ],
          'everyone': null,
        };
      case '/v1/events':
        await addGate?.future;
        if (calendarBreaksOff) throw const SocketException('Broken off.');
        added.add(body);
        return {'id': id};
    }
    throw StateError('No fake for $path');
  }
}

Widget app(Widget home) =>
    MaterialApp(theme: KevinApp.theme(Brightness.light), home: home);

Widget cardOf(ProposalApi api) => app(Scaffold(body: ProposalCard(api, id)));

/// Lets the fake server's answers and the frames after them come in.
/// pumpAndSettle would not end: Kevin always moves.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

List<String> buttons(WidgetTester t) => [
  for (final button in t.widgetList<PushButton>(find.byType(PushButton)))
    button.label,
];

String tag(WidgetTester t) => t
    .widget<Tag>(
      find.descendant(
        of: find.byType(ProposalCard),
        matching: find.byType(Tag),
      ),
    )
    .label;

void main() {
  late ProposalApi api;

  setUp(() {
    api = ProposalApi();
    KevinAvatar.live = false;
    final realPhoneLocked = phoneLocked;
    phoneLocked = () async => false;
    addTearDown(() => phoneLocked = realPhoneLocked);
  });

  final rows = [
    (
      'open',
      const <String, dynamic>{},
      'Add to your calendar?',
      'Personal',
      ['Add it', 'No'],
    ),
    (
      'doing',
      const <String, dynamic>{},
      'Adding to your calendar',
      '',
      ['Try again'],
    ),
    (
      'done',
      {'calendar': 'Family', 'event_id': id},
      'Added to Family',
      '',
      ['Undo'],
    ),
    ('undone', const <String, dynamic>{}, 'Taken back', '', <String>[]),
    (
      'failed',
      {'why': 'It is full.'},
      'Not added',
      'It is full.',
      ['Try again', 'No'],
    ),
    ('dropped', const <String, dynamic>{}, 'Not added', '', <String>[]),
    ('expired', const <String, dynamic>{}, 'Not added', '', <String>[]),
  ];
  for (final (state, result, topLine, note, expectedButtons) in rows) {
    testWidgets('the card of one that is $state', (t) async {
      api.state = state;
      api.result = result;
      await t.pumpWidget(cardOf(api));
      await settle(t);
      expect(tag(t), topLine);
      expect(find.text('Dentist'), findsOneWidget);
      expect(find.text('Tue, Jan 5, 3:00 PM'), findsOneWidget);
      expect(find.text('Main Street 4'), findsOneWidget);
      if (note.isNotEmpty) expect(find.text(note), findsOneWidget);
      expect(buttons(t), expectedButtons);
    });
  }

  testWidgets('a shared calendar is named as one', (t) async {
    api.isShared = true;
    await t.pumpWidget(cardOf(api));
    await settle(t);
    expect(find.text('Personal. Others see this calendar.'), findsOneWidget);
  });

  testWidgets('two fast taps add one event, and Undo takes it back', (t) async {
    api.addGate = Completer();
    await t.pumpWidget(cardOf(api));
    await settle(t);
    await t.tap(find.text('Add it'));
    await t.tap(find.text('Add it'));
    await settle(t);
    expect(tag(t), 'Adding to your calendar');
    api.addGate!.complete();
    await settle(t);
    expect(api.added, hasLength(1));
    expect(tag(t), 'Added to Personal');

    await t.tap(find.text('Undo'));
    await settle(t);
    expect(api.deleted, ['/v1/events/$id']);
    expect(tag(t), 'Taken back');
  });

  testWidgets('a calendar that breaks off can be tried again', (t) async {
    api.calendarBreaksOff = true;
    await t.pumpWidget(cardOf(api));
    await settle(t);
    await t.tap(find.text('Add it'));
    await settle(t);
    expect(api.state, 'failed');
    expect(buttons(t), ['Try again', 'No']);
    api.calendarBreaksOff = false;
    await t.tap(find.text('Try again'));
    await settle(t);
    expect(tag(t), 'Added to Personal');
  });

  test('words that make no event do not claim the proposal', () async {
    api.content = {...dentist, 'start': 'soon'};
    await actAtOnce(api, [id]);
    expect(api.state, 'open');
    expect(api.added, isEmpty);
  });

  testWidgets('No adds nothing', (t) async {
    await t.pumpWidget(cardOf(api));
    await settle(t);
    await t.tap(find.text('No'));
    await settle(t);
    expect(api.state, 'dropped');
    expect(tag(t), 'Not added');
    expect(api.added, isEmpty);
  });

  testWidgets('one that another phone did shows as done', (t) async {
    await t.pumpWidget(cardOf(api));
    await settle(t);
    api.isTakenByAnotherPhone = true;
    await t.tap(find.text('Add it'));
    await settle(t);
    expect(tag(t), 'Added to Personal');
    expect(api.added, isEmpty);
  });

  testWidgets('with no calendar the card cannot add', (t) async {
    api.calendarIsDown = true;
    await t.pumpWidget(cardOf(api));
    await settle(t);
    expect(buttons(t), ['Look again', 'No']);
    api.calendarIsDown = false;
    await t.tap(find.text('Look again'));
    await settle(t);
    expect(buttons(t), ['Add it', 'No']);
    expect(api.added, isEmpty);
  });

  testWidgets('a tap on a locked phone does nothing', (t) async {
    await t.pumpWidget(cardOf(api));
    await settle(t);
    phoneLocked = () async => true;
    await t.tap(find.text('Add it'));
    await settle(t);
    expect(api.state, 'open');
    expect(find.text('Unlock your phone first.'), findsOneWidget);
  });

  testWidgets('a kind that this app does not know shows nothing', (t) async {
    api.kind = 'email_new';
    await t.pumpWidget(cardOf(api));
    await settle(t);
    expect(find.byType(SoftCard), findsNothing);
  });

  testWidgets('the days and times of an event', (t) async {
    late BuildContext context;
    await t.pumpWidget(
      app(
        Builder(
          builder: (built) {
            context = built;
            return const SizedBox();
          },
        ),
      ),
    );
    String words(String start, String? end, {bool allDay = false}) =>
        eventTime(context, {'start': start, 'end': end, 'all_day': allDay});
    expect(
      words('2027-01-05T15:00', '2027-01-05T16:30'),
      'Tue, Jan 5, 3:00 PM to 4:30 PM',
    );
    expect(
      words('2027-01-05T23:00', '2027-01-06T01:00'),
      'Tue, Jan 5, 11:00 PM to Wed, Jan 6, 1:00 AM',
    );
    expect(words('2027-01-05', null, allDay: true), 'Tue, Jan 5, all day');
    expect(
      words('2027-01-05', '2027-01-07', allDay: true),
      'Tue, Jan 5 to Thu, Jan 7, all day',
    );
  });

  group('in the chat', () {
    Future<void> openChat(WidgetTester t) async {
      await t.pumpWidget(
        app(
          ChatScreen(
            api: api,
            conversation: api.chats.first,
            onSignedOut: () {},
          ),
        ),
      );
      await settle(t);
    }

    testWidgets('an old chat asks and never adds', (t) async {
      api.nextProposals = const [id];
      await openChat(t);
      expect(tag(t), 'Add to your calendar?');
      expect(api.added, isEmpty);
    });

    testWidgets('a new answer adds the event once', (t) async {
      await openChat(t);
      api.nextProposals = const [id];
      await t.enterText(find.byType(TextField), 'Add the dentist');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pump(ChatScreen.askEvery);
      await settle(t);
      expect(api.added, hasLength(1));
      expect(tag(t), 'Added to Personal');
    });
  });

  testWidgets('the home screen asks, and keeps the card for Undo', (t) async {
    api.isShared = true;
    t.view.physicalSize = const Size(380, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      app(
        TodayScreen(
          api: api,
          onSignedOut: () {},
          onAsk: () {},
          onOpenErrands: () {},
        ),
      ),
    );
    await settle(t);
    await t.tap(find.text('Add it'));
    await settle(t);
    expect(tag(t), 'Added to Personal');
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('a phone that locked adds nothing before the unlock', (t) async {
    final phone = FakeVoice();
    VoiceScreen.device = () => phone;
    VoiceScreen.askEvery = const Duration(milliseconds: 10);
    VoiceScreen.quiet = const Duration(hours: 1);
    addTearDown(() {
      VoiceScreen.device = PhoneVoice.new;
      VoiceScreen.askEvery = const Duration(milliseconds: 700);
      VoiceScreen.quiet = const Duration(seconds: 12);
    });
    // Open when the ask is sent, locked when the answer comes.
    var locked = true, checks = 0;
    phoneLocked = () async => checks++ > 0 && locked;
    final realAskUnlock = askUnlock;
    askUnlock = () async {};
    addTearDown(() => askUnlock = realAskUnlock);
    api.heardQueue.add('Add the dentist');
    api.nextTools = const ['errands'];
    api.nextProposals = const [id];
    await t.pumpWidget(
      app(VoiceScreen(api: api, panel: true, onSignedOut: () {})),
    );
    await settle(t);
    phone.speak();
    await settle(t);
    expect(
      find.text('Unlock your phone, and I will tell you.'),
      findsOneWidget,
    );
    expect(find.byType(ProposalCard), findsNothing);
    expect(api.added, isEmpty);
    locked = false;
    await settle(t);
    expect(api.added, hasLength(1));
    expect(tag(t), 'Added to Personal');
    await t.pumpWidget(const SizedBox());
  });

  test('one that waits is not marked as being done any more', () async {
    api.isShared = true;
    await actAtOnce(api, [id]);
    expect(actingAtOnce, isEmpty);
    expect(api.state, 'open');
  });
}
