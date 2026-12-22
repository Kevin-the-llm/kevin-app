// The phone's clock and icons at the top must be readable on each screen.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:kevin/picture.dart';
import 'package:kevin/stage.dart';
import 'package:material_ui/material_ui.dart';

import 'screens_test.dart' show FakeApi;
import 'store_upgrade_test.dart' show useSecureBox;

void main() {
  setUp(() => KevinAvatar.live = false);

  /// Shows [home] and returns the colour of the phone's clock on it.
  Future<Brightness?> clockColour(
    WidgetTester t,
    Widget home,
    Brightness theme,
  ) async {
    await t.pumpWidget(MaterialApp(theme: KevinApp.theme(theme), home: home));
    await t.pumpAndSettle();
    return SystemChrome.latestStyle?.statusBarIconBrightness;
  }

  Widget signIn() =>
      LoginScreen(api: FakeApi(), onDone: () {}, onChangeServer: () {});

  testWidgets('the clock is dark on the light sign-in screen', (t) async {
    expect(await clockColour(t, signIn(), Brightness.light), Brightness.dark);
  });

  testWidgets('the clock is light on the dark sign-in screen', (t) async {
    expect(await clockColour(t, signIn(), Brightness.dark), Brightness.light);
  });

  testWidgets('at night the clock is dark on a screen above the home screen', (
    t,
  ) async {
    KevinStage.now = () => DateTime(2026, 12, 22, 23);
    addTearDown(() => KevinStage.now = DateTime.now);
    useSecureBox();
    await t.pumpWidget(const KevinApp());
    await t.pump();
    final navigator = t.state<NavigatorState>(find.byType(Navigator).first);
    void open(Widget screen) =>
        navigator.push(MaterialPageRoute<void>(builder: (_) => screen));

    open(HomeScreen(api: FakeApi(), onSignedOut: () {}));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.light);

    open(ChatScreen(api: FakeApi(), conversation: null, onSignedOut: () {}));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.dark);
  });

  testWidgets('the clock stays light above a picture', (t) async {
    final picture = PictureScreen(api: FakeApi(), path: '/images/a.png');
    expect(await clockColour(t, picture, Brightness.light), Brightness.light);
  });
}
