import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:kevin/report.dart';

import 'screens_test.dart' show FakeApi, app;

Message _answer(String text) => Message(
  id: 'a1',
  fromUser: false,
  text: text,
  tools: const [],
  pictures: const [],
  failed: false,
);

void main() {
  setUpAll(() => KevinAvatar.live = false);

  test('a report holds the answer and goes to the app\'s issues', () {
    final address = reportAddress(_answer('Soup.'));
    expect(address.toString(), startsWith('$reportIssuesAddress?'));
    expect(address.queryParameters['body'], contains('> Soup.'));
  });

  test('a long answer is cut so the address stays short', () {
    final address = reportAddress(_answer('a' * 5000));
    final body = address.queryParameters['body']!;
    expect(body.length, lessThan(reportTextLimit + 300));
    expect(body, contains('…'));
  });

  testWidgets('the flag on Kevin\'s answer opens a report of that answer', (
    t,
  ) async {
    final opened = <Uri>[];
    openReport = (address) async {
      opened.add(address);
      return null;
    };
    final api = FakeApi();
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Report this answer'));
    await t.pumpAndSettle();
    await t.tap(find.text('Open GitHub'));
    await t.pumpAndSettle();

    expect(opened, hasLength(1));
    final body = opened.single.queryParameters['body']!;
    expect(body, contains('Soup.'));
    expect(body, isNot(contains('What can I cook?')));
  });
}
