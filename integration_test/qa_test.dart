// The QA test: the real app on a test phone, against a throwaway Kevin with
// a fake model and made-up errands. The home server runs it for every pull
// request (kt-qa.sh in ai-home-server-infra), which passes the address and
// a one-run account as --dart-define values.
//
// The steps are one test, in the order a person does them, because each
// needs the sign-in before it.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kevin/look.dart';
import 'package:kevin/main.dart' as app;
import 'package:material_ui/material_ui.dart';

const _server = String.fromEnvironment('QA_KEVIN');
const _email = String.fromEnvironment('QA_KEVIN_EMAIL');
const _password = String.fromEnvironment('QA_KEVIN_PASSWORD');

// What the QA server holds for this account (kt-qa-seed-errands.py) and what
// its fake model answers (fake_model.py in ai-home-server-k8s).
const _seededQuestion = 'May Kevin read qa.example for you?';
const _seededNudge = 'QA rain at 3. The QA picnic is at 4.';
const _modelAnswer = 'QA answer.';

/// Waits until [finder] finds something. Not pumpAndSettle: Kevin's
/// animations never stop, so the app never settles.
Future<void> _waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 60),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Not on the screen after ${timeout.inSeconds} seconds: $finder');
    }
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _tapWhenShown(WidgetTester tester, Finder finder) async {
  await _waitFor(tester, finder);
  await tester.ensureVisible(finder.first);
  await tester.pump(const Duration(milliseconds: 500));
  await tester.tap(finder.first);
  await tester.pump(const Duration(milliseconds: 500));
}

/// Goes back to the home screen from a screen on top of it.
Future<void> _goBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await _waitFor(tester, find.byTooltip('Errands'));
  await tester.pump(const Duration(seconds: 1));
}

/// Types the server's address, and trusts the QA certificate authority that
/// kt-qa.sh added to the phone.
Future<void> _connectToServer(WidgetTester tester) async {
  await _waitFor(tester, find.text('Server address'));
  await tester.enterText(find.byType(TextField), _server);
  await _tapWhenShown(tester, find.text('Continue'));
  await _waitFor(tester, find.text('Trust this certificate?'));
  await _tapWhenShown(tester, find.widgetWithText(TextButton, 'Trust'));
}

Future<void> _signIn(WidgetTester tester) async {
  await _waitFor(tester, find.widgetWithText(TextField, 'Email'));
  await tester.enterText(find.widgetWithText(TextField, 'Email'), _email);
  await tester.enterText(find.widgetWithText(TextField, 'Password'), _password);
  await _tapWhenShown(tester, find.widgetWithText(FilledButton, 'Sign in'));
}

Future<void> _checkErrandsAndDiary(WidgetTester tester) async {
  await _tapWhenShown(tester, find.byTooltip('Errands'));
  await _waitFor(tester, find.textContaining('a rain chance of 60%'));
  await _waitFor(tester, find.text('Waits for your answer on the home screen'));
  await _goBack(tester);

  await _tapWhenShown(tester, find.byTooltip('Diary'));
  await _waitFor(tester, find.text(_seededNudge));
  await _goBack(tester);
}

Future<void> _askKevin(WidgetTester tester) async {
  await _tapWhenShown(tester, find.byType(AskBar));
  final messageBox = find.widgetWithText(TextField, 'Message Kevin');
  await _waitFor(tester, messageBox);
  await tester.enterText(messageBox, 'Hello from the QA test');
  await _tapWhenShown(tester, find.byTooltip('Send'));
  await _waitFor(tester, find.textContaining(_modelAnswer, findRichText: true));
  await _goBack(tester);
}

Future<void> _signOut(WidgetTester tester) async {
  await _tapWhenShown(tester, find.byTooltip('Settings'));
  final signOutButton = find.text('Sign out');
  await tester.scrollUntilVisible(
    signOutButton,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await _tapWhenShown(tester, signOutButton);
  await _waitFor(tester, find.widgetWithText(FilledButton, 'Sign in'));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('connect, sign in, see errands, chat and sign out', (
    tester,
  ) async {
    expect(_server, isNotEmpty, reason: 'Run this with kt-qa.sh');
    await app.main();
    await _connectToServer(tester);
    await _signIn(tester);
    await _waitFor(tester, find.text(_seededQuestion));
    await _checkErrandsAndDiary(tester);
    await _askKevin(tester);
    await _signOut(tester);
  }, timeout: const Timeout(Duration(minutes: 10)));
}
