import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/demo_api.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:kevin/memory.dart';
import 'package:kevin/settings.dart';
import 'package:kevin/today.dart';
import 'package:material_ui/material_ui.dart';

/// A server from before the inbox.
class OldServerApi extends DemoApi {
  @override
  Future<Map<String, bool>> memorySwitches() async =>
      throw ApiError(404, 'not found');

  @override
  Future<List<SavedMemory>> memories() async =>
      throw ApiError(404, 'not found');
}

/// Another phone has just answered the waiting fact.
class AnsweredElsewhereApi extends DemoApi {
  @override
  Future<void> answerMemory(String name, bool keep) async {
    await super.answerMemory(name, true);
    throw ApiError(404, 'not found');
  }
}

Widget app(Widget home) =>
    MaterialApp(theme: KevinApp.theme(Brightness.light), home: home);

/// A phone, tall enough that every card is built.
void useTallScreen(WidgetTester t) {
  t.view.physicalSize = const Size(380, 6000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  setUp(() => KevinAvatar.live = false);

  testWidgets('a waiting fact is saved after a yes', (t) async {
    useTallScreen(t);
    final api = DemoApi();
    await t.pumpWidget(app(MemoryScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(
      find.text("From a text message, in somebody else's words."),
      findsOne,
    );
    await t.tap(find.text('Yes'));
    await t.pumpAndSettle();
    expect(find.text('Remember this?'), findsNothing);
    expect(find.text('Soccer practice moved to Tuesdays'), findsOne);
    expect((await api.memories()).any((memory) => memory.waits), isFalse);
  });

  testWidgets('a reminder Kevin set can be undone', (t) async {
    useTallScreen(t);
    final api = DemoApi();
    await t.pumpWidget(app(MemoryScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(find.textContaining('From the calendar'), findsOne);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(find.textContaining('tent'), findsNothing);
    expect(await api.reminders(), isEmpty);
  });

  testWidgets('forgetting asks first', (t) async {
    useTallScreen(t);
    final api = DemoApi();
    await t.pumpWidget(app(MemoryScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.tap(find.text('Forget'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(await api.memories(), hasLength(2));
    await t.tap(find.text('Forget'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Forget'));
    await t.pumpAndSettle();
    expect(await api.memories(), hasLength(1));
  });

  testWidgets('the home screen asks about a waiting fact', (t) async {
    useTallScreen(t);
    final api = DemoApi();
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
    await t.pumpAndSettle();
    final card = find.byType(WaitingMemoryCard);
    await t.tap(find.descendant(of: card, matching: find.text('No')));
    await t.pumpAndSettle();
    expect(card, findsNothing);
    expect(await api.memories(), hasLength(1));
  });

  testWidgets('a fact answered on another phone goes away', (t) async {
    useTallScreen(t);
    await t.pumpWidget(
      app(
        TodayScreen(
          api: AnsweredElsewhereApi(),
          onSignedOut: () {},
          onAsk: () {},
          onOpenErrands: () {},
        ),
      ),
    );
    await t.pumpAndSettle();
    final card = find.byType(WaitingMemoryCard);
    await t.tap(find.descendant(of: card, matching: find.text('Yes')));
    await t.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.textContaining('does not answer'), findsNothing);
  });

  testWidgets('the switch is saved on the server', (t) async {
    useTallScreen(t);
    final api = DemoApi();
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.tap(find.text("Kevin's memory"));
    await t.pumpAndSettle();
    expect((await api.memorySwitches())[chatSource], isFalse);
  });

  testWidgets('an older server shows nothing about it', (t) async {
    useTallScreen(t);
    final api = OldServerApi();
    await t.pumpWidget(app(SettingsScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(find.text("Kevin's memory"), findsNothing);
  });

  test('a memory from the server is read, and a broken one skipped', () {
    final memory = SavedMemory.from({
      'name': 'm1',
      'content': 'Sam likes trains',
      'source': 'email',
      'state': 'waiting',
      'can_delete': true,
    });
    expect(memory!.waits, isTrue);
    expect(memory.source, 'email');
    expect(SavedMemory.from({'name': 'm1'}), isNull);
    expect(fromWhere('fax'), '');
  });

  test('a reminder has the time of this phone', () {
    final reminder = Reminder.from({
      'id': 'r1',
      'at': '2026-12-27T16:00:00Z',
      'text': 'Pack the tent',
    });
    expect(reminder!.at.isUtc, isFalse);
  });
}
