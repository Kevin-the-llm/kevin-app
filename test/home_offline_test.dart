// The home screen with no network, and with only the errand server off.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:material_ui/material_ui.dart';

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

/// Offline at first, and the check of the chat server hangs until [gate].
class SlowCheckApi extends FakeApi {
  bool online = false;
  final gate = Completer<bool>();

  @override
  Future<List<Approval>> approvals() async {
    if (!online) throw const SocketException('no network');
    return const [];
  }

  @override
  Future<bool> reachable() => gate.future;
}

/// An account that is not an owner's, on a phone with no network at first.
class NotOwnerOfflineApi extends FakeApi {
  bool online = false;

  @override
  Future<List<Approval>> approvals() async {
    if (!online) throw const SocketException('no network');
    throw NotForThisAccount();
  }

  @override
  Future<bool> reachable() async => online;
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

  testWidgets('a slow check does not hide the words or bring them back', (
    t,
  ) async {
    final api = SlowCheckApi();
    await t.pumpWidget(app(HomeScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(find.text('The errand server does not answer.'), findsOneWidget);

    api.online = true;
    await t.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.cloud_off), findsNothing);
    api.gate.complete(false);
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.cloud_off), findsNothing);
  });

  testWidgets('the offline words go away when the network is back', (t) async {
    final api = NotOwnerOfflineApi();
    await t.pumpWidget(app(HomeScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(find.text('The app cannot reach the server.'), findsOneWidget);

    api.online = true;
    await t.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(find.text('The app cannot reach the server.'), findsNothing);
    expect(find.textContaining('Nothing waits for you.'), findsOneWidget);
  });
}
