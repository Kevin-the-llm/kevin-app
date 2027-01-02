// What Kevin says on his own names where he found it, and a tap opens that.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/errands.dart';
import 'package:kevin/found_in.dart';
import 'package:kevin/found_task.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/link.dart';
import 'package:kevin/nudges.dart';
import 'package:kevin/today.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import 'screens_test.dart' show FakeApi, app;

const _email = 'https://mail.example.com/#/email/m_12ab';

void main() {
  final opened = <Uri>[];
  final realOpenInBrowser = openInBrowser;
  String? problem;

  setUp(() {
    KevinAvatar.live = false;
    opened.clear();
    problem = null;
    openInBrowser = (address) async {
      opened.add(address);
      return problem;
    };
  });
  tearDown(() => openInBrowser = realOpenInBrowser);

  test('each of Kevin\'s apps has its own words', () {
    expect(openWords(_email), 'Open the email');
    expect(openWords('https://c.example.com/#/event/a-1/5'), 'Open the event');
    expect(openWords('https://t.example.com/#/task/a-1'), 'Open the task');
    expect(openWords('kevintexts://thread/7'), 'Open the chat');
    const oneText = 'kevintexts://thread/7?text=s5&time=1799510400000';
    expect(openWords(oneText), 'Open the text');
    for (final other in [null, '', 'https://example.com', 'm1', 'file:///a']) {
      expect(openWords(other), isNull);
    }
  });

  test('a notification names the source on its own line', () {
    expect(
      withSource('Camp is on Monday.', 'text'),
      'Camp is on Monday.\nFrom a text message.',
    );
    expect(withSource('Take the bins out', null), 'Take the bins out');
  });

  test('only a link to a Kevin app opens from a notification', () async {
    await openFound('https://example.com/#/other');
    await openFound('name-of-a-memory');
    expect(opened, isEmpty);
    await openFound(_email);
    expect(opened, [Uri.parse(_email)]);
  });

  test('the server\'s link is read from every answer', () {
    final json = {
      'id': 'e1',
      'at': '2027-01-04T18:00:00-06:00',
      'text': 'Camp',
      'title': 'Camp',
      'name': 'm1',
      'content': 'Camp',
      'link': _email,
    };
    expect(Reminder.from(json)!.link, _email);
    expect(FoundTask.from(json)!.link, _email);
    expect(SavedMemory.from(json)!.link, _email);
    expect(Reminder.from({...json, 'link': 5})!.link, isNull);
    const push =
        '{"id":"a","time":1,"event":"message","message":"Camp","click":"$_email"}';
    expect(parsePoll(push).single.link, _email);
  });

  testWidgets('the home card says where from, and a tap opens it', (t) async {
    final api = FakeApi();
    api.rows
      ..clear()
      ..add(
        ActivityItem(
          DateTime.now(),
          'fired',
          'Reminder: Camp is on Monday.',
          source: 'email',
          link: _email,
        ),
      );
    await t.pumpWidget(
      app(
        TodayScreen(
          api: api,
          onSignedOut: () {},
          onAsk: () {},
          onOpenChats: () {},
          onOpenErrands: () {},
          onOpenBrief: () {},
          onOpenSettings: () {},
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('From an email'), findsOneWidget);
    await t.ensureVisible(find.text('Open the email'));
    await t.pumpAndSettle();
    await t.tap(find.text('Open the email'));
    await t.pumpAndSettle();
    expect(opened, [Uri.parse(_email)]);
  });

  testWidgets('the diary opens an added task, or says why not', (t) async {
    final api = FakeApi();
    api.rows
      ..clear()
      ..add(
        ActivityItem(
          DateTime.now(),
          'todo-added',
          'Buy milk',
          link: 'https://tasks.example.com/#/task/a-1',
        ),
      );
    problem = 'missing';
    await t.pumpWidget(
      app(
        Scaffold(
          body: ActivityScreen(api: api, onSignedOut: () {}, visible: true),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Open the task'));
    await t.pumpAndSettle();
    expect(find.text('The app for this is not on this phone.'), findsOneWidget);
  });
}
