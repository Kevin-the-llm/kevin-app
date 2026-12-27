import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/demo_api.dart';
import 'package:kevin/memory_questions.dart';
import 'package:kevin/store.dart';

import 'store_upgrade_test.dart' show useSecureBox;

/// The server cannot be reached.
class AwayApi extends DemoApi {
  @override
  Future<void> answerMemory(String name, bool keep) async =>
      throw ApiError(502, 'away');
}

final vet = SavedMemory('vet-1', 'Rex has a vet appointment', waits: true);
final saved = SavedMemory('milk-2', 'Sam likes oat milk');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(useSecureBox);

  test('only a memory that waits is asked, and only once', () {
    final plan = planQuestions([vet, saved], {});
    expect(plan.toAsk, [vet]);
    expect(plan.toCancel, isEmpty);
    expect(planQuestions([vet, saved], {'vet-1'}).toAsk, isEmpty);
  });

  test('a new install asks again about what still waits', () async {
    expect(await Store.askedMemories(), isEmpty);
    expect(planQuestions([vet], await Store.askedMemories()).toAsk, [vet]);
  });

  test('one answered elsewhere loses its notification', () {
    final answered = SavedMemory('vet-1', vet.content);
    expect(planQuestions([answered], {'vet-1'}).toCancel, ['vet-1']);
    expect(planQuestions([], {'vet-1'}).toCancel, ['vet-1']);
  });

  test('the question has Yes and No, and hides on a locked phone', () {
    final android = questionDetails(vet.content).android!;
    expect(
      [for (final button in android.actions!) button.title],
      ['Yes', 'No'],
    );
    expect(android.visibility, NotificationVisibility.secret);
  });

  test('a yes saves the memory and a no drops it', () async {
    for (final keep in [true, false]) {
      final api = DemoApi();
      await sendAnswer(api, 'm1', keep: keep);
      final names = [for (final memory in await api.memories()) memory.name];
      expect(names.contains('m1'), keep);
      expect((await api.memories()).any((memory) => memory.waits), isFalse);
    }
  });

  test('an answer that did not arrive is asked again', () async {
    await Store.setAskedMemories({'vet-1', 'other-2'});
    await expectLater(
      sendAnswer(AwayApi(), 'vet-1', keep: true),
      throwsA(isA<ApiError>()),
    );
    expect(await Store.askedMemories(), {'other-2'});
  });

  test('the server says whose words they are', () {
    final json = {'name': 'a', 'content': 'b', 'state': 'waiting'};
    final fromOthers = SavedMemory.from({...json, 'written_by': 'others'});
    expect(fromOthers!.isFromOthers, isTrue);
    final fromPerson = SavedMemory.from({...json, 'written_by': 'person'});
    expect(fromPerson!.isFromOthers, isFalse);
    expect(SavedMemory.from(json)!.isFromOthers, isTrue);
    final savedJson = {...json, 'state': 'saved'};
    expect(SavedMemory.from(savedJson)!.isFromOthers, isFalse);
  });
}
