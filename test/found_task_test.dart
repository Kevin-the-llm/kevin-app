import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/demo_api.dart';
import 'package:kevin/found_task.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:kevin/store.dart';
import 'package:kevin/task_questions.dart';
import 'package:kevin/today.dart';
import 'package:material_ui/material_ui.dart';

import 'store_upgrade_test.dart' show useSecureBox;

const form = FoundTask('t1', 'Send the form back', source: 'email');

/// The server refuses each answer with [status].
class RefusingApi extends DemoApi {
  RefusingApi(this.status);
  final int status;

  @override
  Future<void> answerFoundTask(String id, bool keep) async {
    if (status == 404) await super.answerFoundTask(id, keep);
    throw ApiError(status, 'Open Kevin Tasks once, then say yes again.');
  }
}

/// Remembers the answers.
class AnswerApi extends DemoApi {
  final answers = <(String, bool)>[];

  @override
  Future<void> answerFoundTask(String id, bool keep) async {
    answers.add((id, keep));
    await super.answerFoundTask(id, keep);
  }
}

Future<void> showHome(WidgetTester t, Api api) async {
  t.view.physicalSize = const Size(380, 6000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: KevinApp.theme(Brightness.light),
      home: TodayScreen(
        api: api,
        onSignedOut: () {},
        onAsk: () {},
        onOpenErrands: () {},
      ),
    ),
  );
  await t.pumpAndSettle();
}

Finder onCard(String words) =>
    find.descendant(of: find.byType(FoundTaskCard), matching: find.text(words));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    KevinAvatar.live = false;
    useSecureBox();
  });

  test('a task from the server', () {
    final task = FoundTask.from({
      'id': 't1',
      'title': 'Send \u202ethe form',
      'date': '2027-01-09',
      'source': 'email',
    })!;
    expect(task.title, 'Send the form');
    expect(task.day, DateTime(2027, 1, 9));
    expect(
      FoundTask.from({'id': 't1', 'title': 'Call', 'date': null})!.day,
      isNull,
    );
    expect(FoundTask.from({'id': 't1'}), isNull);
    expect(FoundTask.from('odd'), isNull);
  });

  test('a phone asks once, and drops what was answered elsewhere', () {
    expect(notAskedYet([form], {}), [form]);
    expect(notAskedYet([form], {'t1'}), isEmpty);
    expect(answeredElsewhere([form], {'t1', 't2'}), {'t2'});
  });

  test('the question has Yes and No, and hides on a locked phone', () {
    final android = taskQuestionDetails(form.title).android!;
    expect(
      [for (final button in android.actions!) button.title],
      ['Yes', 'No'],
    );
    expect(android.visibility, NotificationVisibility.secret);
  });

  test('an answer that did not arrive is asked again', () async {
    await Store.setAskedTasks({'t1', 't2'});
    await expectLater(
      sendTaskAnswer(RefusingApi(502), 't1', keep: true),
      throwsA(isA<ApiError>()),
    );
    expect(await Store.askedTasks(), {'t2'});
  });

  test('a refused button is not asked again and again', () async {
    await Store.setAskedTasks({'t1'});
    await answerTaskButton(RefusingApi(409), 't1', keep: true);
    expect(await Store.askedTasks(), {'t1'});
    await answerTaskButton(RefusingApi(404), 't1', keep: true);
    expect(await Store.askedTasks(), isEmpty);
  });

  for (final (button, keep) in [('Yes', true), ('No', false)]) {
    testWidgets('$button on the home screen answers the task', (t) async {
      final api = AnswerApi();
      await showHome(t, api);
      expect(onCard('Send the school form back'), findsOne);
      expect(
        onCard("For Fri, Dec 18. From an email, in somebody else's words."),
        findsOne,
      );
      await t.tap(onCard(button));
      await t.pumpAndSettle();
      expect(api.answers, [('t1', keep)]);
      expect(find.byType(FoundTaskCard), findsNothing);
    });
  }

  testWidgets('one that could not be added stays, and says why', (t) async {
    await showHome(t, RefusingApi(409));
    await t.tap(onCard('Yes'));
    await t.pumpAndSettle();
    expect(find.textContaining('Open Kevin Tasks once'), findsOne);
    expect(find.byType(FoundTaskCard), findsOne);
  });

  testWidgets('one answered on another phone goes away', (t) async {
    await showHome(t, RefusingApi(404));
    await t.tap(onCard('Yes'));
    await t.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(FoundTaskCard), findsNothing);
  });
}
