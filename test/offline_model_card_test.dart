// The "Offline Kevin" switch, with a fake phone behind it.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/offline_model_card.dart';
import 'package:kevin/store.dart';
import 'package:material_ui/material_ui.dart';

import 'screens_test.dart' show app;

import 'store_upgrade_test.dart' show useSecureBox;

const _sizeBytes = 3486040064;
const _spaceBytes = 5786040064;

/// Answers like OfflineModel.kt, and keeps what the app asked for.
class FakePhone {
  FakePhone({this.isSupported = true, this.state = 'off', this.reason = ''});
  final bool isSupported;
  String state;
  String reason;
  int doneBytes = 0;

  /// What "start" answers. Null: the download starts.
  String? startTrouble;
  final asked = <MethodCall>[];

  Future<Object?> answer(MethodCall call) async {
    asked.add(call);
    switch (call.method) {
      case 'isSupported':
        return isSupported;
      case 'status':
        return {
          'state': state,
          'reason': reason,
          'doneBytes': doneBytes,
          'sizeBytes': _sizeBytes,
          'spaceBytes': _spaceBytes,
        };
      case 'start':
        if (startTrouble == null) state = 'downloading';
        return startTrouble;
      case 'turnOff':
        state = 'off';
    }
    return null;
  }

  List<MethodCall> callsOf(String method) => [
    for (final call in asked)
      if (call.method == method) call,
  ];
}

Future<void> showCard(WidgetTester t, FakePhone phone) async {
  const channel = MethodChannel('io.github.kevin_the_llm.kevin/offline_model');
  final messenger = t.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, phone.answer);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  await t.pumpWidget(app(const Scaffold(body: OfflineModelCard())));
  await t.pump();
  await t.pump();
}

Future<void> tapAndWait(WidgetTester t, Finder finder) async {
  await t.tap(finder);
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('a phone that is too small shows no switch', (t) async {
    await showCard(t, FakePhone(isSupported: false));
    expect(find.text('Offline Kevin'), findsNothing);
  });

  testWidgets('nothing is downloaded before a yes', (t) async {
    final phone = FakePhone();
    await showCard(t, phone);
    expect(
      find.textContaining('downloads 3.5 GB. It then uses 5.8 GB'),
      findsOneWidget,
    );

    await tapAndWait(t, find.byType(Switch));
    await tapAndWait(t, find.text('Cancel'));
    expect(phone.callsOf('start'), isEmpty);
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('it downloads on Wi-Fi, checks the file and is ready', (t) async {
    final phone = FakePhone();
    await showCard(t, phone);
    await tapAndWait(t, find.byType(Switch));
    await tapAndWait(t, find.text('Only on Wi-Fi'));
    expect(phone.callsOf('start').single.arguments, {
      'mayUseMobileData': false,
    });

    phone.doneBytes = 1200000000;
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.text('Downloading: 1.2 GB of 3.5 GB.'), findsOneWidget);

    phone.state = 'checking';
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.text('Checking the download...'), findsOneWidget);

    phone.state = 'ready';
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.text('Ready. It uses 5.8 GB on this phone.'), findsOneWidget);
  });

  testWidgets('mobile data is used only when the person says so', (t) async {
    final phone = FakePhone();
    await showCard(t, phone);
    await tapAndWait(t, find.byType(Switch));
    await tapAndWait(t, find.text('Also on mobile data'));
    expect(phone.callsOf('start').single.arguments, {'mayUseMobileData': true});
    // Stops the look every second, which the test must not leave behind.
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('it says that the download waits for Wi-Fi', (t) async {
    await showCard(t, FakePhone(state: 'waiting', reason: 'wifi'));
    expect(find.text('The download waits for Wi-Fi.'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a full phone starts no download and says why', (t) async {
    final phone = FakePhone()..startTrouble = 'space';
    await showCard(t, phone);
    await tapAndWait(t, find.byType(Switch));
    await tapAndWait(t, find.text('Only on Wi-Fi'));
    expect(find.textContaining('too little free space'), findsOneWidget);
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('a failed download can be tried again', (t) async {
    final phone = FakePhone(state: 'failed', reason: 'stopped');
    await showCard(t, phone);
    expect(find.text('The download did not work.'), findsOneWidget);
    await tapAndWait(t, find.text('Try again'));
    await tapAndWait(t, find.text('Only on Wi-Fi'));
    expect(phone.callsOf('start'), hasLength(1));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('turning it off asks first, then deletes the model and the day', (
    t,
  ) async {
    useSecureBox();
    await Store.setDayCopy('{}');
    final phone = FakePhone(state: 'ready');
    await showCard(t, phone);
    await tapAndWait(t, find.byType(Switch));
    await tapAndWait(t, find.text('Cancel'));
    expect(phone.callsOf('turnOff'), isEmpty);

    await tapAndWait(t, find.byType(Switch));
    await tapAndWait(t, find.text('Turn off'));
    expect(phone.callsOf('turnOff'), hasLength(1));
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(await Store.dayCopy(), isNull);
  });
}
