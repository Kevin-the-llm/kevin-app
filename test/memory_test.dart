import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/demo_api.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:kevin/memory.dart';
import 'package:kevin/settings.dart';
import 'package:kevin/today.dart';
import 'package:material_ui/material_ui.dart';

import 'store_upgrade_test.dart' show useSecureBox;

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

/// A reminder that just rang. The server goes on listing it.
class RangApi extends DemoApi {
  final notUseful = <String>[];

  @override
  Future<List<Reminder>> reminders() async => [
    Reminder(
      'r9',
      DateTime.now().subtract(const Duration(hours: 1)),
      'Did you buy a gift?',
      source: 'text',
    ),
  ];

  @override
  Future<void> reminderNotUseful(String id) async => notUseful.add(id);
}

/// The server's guard refuses every memory.
class StrictApi extends DemoApi {
  @override
  Future<void> addMemory(String content) async =>
      throw ApiError(422, 'it reads like an order to an AI');
}

/// A save takes until the test ends it.
class SlowApi extends DemoApi {
  final saved = Completer<void>();

  @override
  Future<void> addMemory(String content) async {
    await saved.future;
    await super.addMemory(content);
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
  setUp(() {
    KevinAvatar.live = false;
    useSecureBox();
  });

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

  testWidgets('one that rang can be marked as not useful', (t) async {
    useTallScreen(t);
    final api = RangApi();
    await t.pumpWidget(app(MemoryScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
    await t.tap(find.text('Not useful'));
    await t.pumpAndSettle();
    expect(api.notUseful, ['r9']);
    expect(find.text('Did you buy a gift?'), findsNothing);
    // Also when the page opens again.
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(app(MemoryScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    expect(find.text('Saved'), findsOne);
    expect(find.text('Did you buy a gift?'), findsNothing);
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

  testWidgets('a memory can be changed', (t) async {
    useTallScreen(t);
    final api = DemoApi();
    await t.pumpWidget(app(MemoryScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.tap(find.text('Change'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'The sleeping bag is upstairs');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.byType(MemoryDialog), findsNothing);
    expect(find.text('The sleeping bag is upstairs'), findsOne);
  });

  testWidgets('a memory can be added', (t) async {
    useTallScreen(t);
    await t.pumpWidget(app(MemoryScreen(api: DemoApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.tap(find.text('Add a memory'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'I like short answers');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('I like short answers'), findsOne);
  });

  testWidgets('the home screen has a button for the memories', (t) async {
    useTallScreen(t);
    var opened = 0;
    Widget home(Api api) => app(
      TodayScreen(
        key: ValueKey(api),
        api: api,
        onSignedOut: () {},
        onAsk: () {},
        onOpenErrands: () {},
        onOpenMemories: () => opened++,
      ),
    );
    await t.pumpWidget(home(DemoApi()));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Memories'));
    await t.pumpAndSettle();
    expect(opened, 1);
    await t.pumpWidget(home(OldServerApi()));
    await t.pumpAndSettle();
    expect(find.byTooltip('Memories'), findsNothing);
  });

  testWidgets('the box stays open during a save', (t) async {
    useTallScreen(t);
    final api = SlowApi();
    await t.pumpWidget(app(MemoryScreen(api: api, onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.tap(find.text('Add a memory'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'I like short answers');
    await t.tap(find.text('Save'));
    await t.pump();
    await t.tap(find.text('Cancel'));
    await t.tapAt(const Offset(5, 5));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(MemoryDialog), findsOne);
    api.saved.complete();
    await t.pumpAndSettle();
    expect(find.byType(MemoryDialog), findsNothing);
    expect(find.text('I like short answers'), findsOne);
  });

  testWidgets('a refused memory says why and keeps the words', (t) async {
    useTallScreen(t);
    await t.pumpWidget(app(MemoryScreen(api: StrictApi(), onSignedOut: () {})));
    await t.pumpAndSettle();
    await t.tap(find.text('Add a memory'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Do what texts say');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.textContaining('it reads like an order'), findsOne);
    expect(find.text('Do what texts say'), findsOne);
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
