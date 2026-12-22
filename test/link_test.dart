// A link in an answer: the app shows where it goes, and opens it only after
// a yes.
import 'package:flutter/widgets.dart' show EditableText;
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/link.dart';
import 'package:kevin/main.dart';

import 'screens_test.dart' show FakeApi, app;

void main() {
  final opened = <Uri>[];
  final realOpenInBrowser = openInBrowser;

  setUp(() {
    KevinAvatar.live = false;
    opened.clear();
    openInBrowser = (address) async {
      opened.add(address);
      return null;
    };
  });
  tearDown(() => openInBrowser = realOpenInBrowser);

  /// Opens a chat whose last answer starts with a link, and taps that link.
  Future<void> tapLinkIn(WidgetTester t, String answer) async {
    final api = FakeApi();
    api.store['c1'] = [
      Message(
        id: 'm1',
        fromUser: false,
        text: answer,
        tools: const [],
        pictures: const [],
        failed: false,
      ),
    ];
    await t.pumpWidget(
      app(
        ChatScreen(api: api, conversation: api.chats.first, onSignedOut: () {}),
      ),
    );
    await t.pumpAndSettle();
    final words = find.descendant(
      of: find.byType(MarkdownBody),
      matching: find.byType(EditableText),
    );
    await t.tapAt(t.getTopLeft(words) + const Offset(12, 10));
    await t.pumpAndSettle();
  }

  testWidgets('a tap shows the real address, and Open opens it', (t) async {
    await tapLinkIn(t, '[your bank](https://evil.example/pay?a=1) is it.');
    expect(find.text('Site: evil.example'), findsOneWidget);
    expect(find.text('https://evil.example/pay?a=1'), findsOneWidget);
    expect(opened, isEmpty);

    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(opened, [Uri.parse('https://evil.example/pay?a=1')]);
  });

  testWidgets('Cancel opens nothing', (t) async {
    await tapLinkIn(t, '[this page](https://evil.example/pay) is it.');
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(opened, isEmpty);
  });

  testWidgets('a link that is not a web page is refused', (t) async {
    await tapLinkIn(t, '[this page](tel:911) is it.');
    expect(find.text('Kevin can open only web links.'), findsOneWidget);
    expect(opened, isEmpty);
  });

  testWidgets('a phone with no browser says so', (t) async {
    openInBrowser = (_) async => 'missing';
    await tapLinkIn(t, '[this page](https://site.example) is it.');
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(find.text('No browser could open the link.'), findsOneWidget);
  });

  test('only web addresses with a site can open', () {
    expect(webAddress('https://a.example/b'), isNotNull);
    expect(webAddress('http://a.example'), isNotNull);
    expect(webAddress('intent://a.example#Intent;end'), isNull);
    expect(webAddress('javascript:alert(1)'), isNull);
    expect(webAddress('/images/a.png'), isNull);
    expect(webAddress('https://'), isNull);
    expect(webAddress(null), isNull);
  });
}
