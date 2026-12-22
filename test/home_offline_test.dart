// The home screen with no network, and with only the errand server off.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';

import 'screens_test.dart' show FakeApi, app;

/// The errand server does not answer. [chatWorks]: the chat server does.
class OfflineApi extends FakeApi {
  OfflineApi({required this.chatWorks});
  final bool chatWorks;

  @override
  Future<List<Approval>> approvals() async =>
      throw const SocketException('no answer');

  @override
  Future<bool> reachable() async {
    if (!chatWorks) throw const SocketException('no network');
    return true;
  }
}

void main() {
  setUp(() => KevinAvatar.live = false);

  Future<void> openHome(WidgetTester t, {required bool chatWorks}) async {
    final api = OfflineApi(chatWorks: chatWorks);
    await t.pumpWidget(app(HomeScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
  }

  testWidgets('with no network it does not say that you can chat', (t) async {
    await openHome(t, chatWorks: false);
    expect(find.text('The app cannot reach the server.'), findsOneWidget);
    expect(find.textContaining('You can still chat.'), findsNothing);
    expect(find.textContaining('Nothing waits for you.'), findsNothing);
  });

  testWidgets('with only the errand server off you can still chat', (t) async {
    await openHome(t, chatWorks: true);
    expect(find.textContaining('You can still chat.'), findsOneWidget);
    expect(find.textContaining('Nothing waits for you.'), findsNothing);
  });
}
