// The number on the Errands button: only errands this person has not seen.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/errands.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/look.dart';
import 'package:kevin/main.dart';
import 'package:kevin/store.dart';
import 'package:material_ui/material_ui.dart';

import 'screens_test.dart' show FakeApi, app;
import 'store_upgrade_test.dart' show useSecureBox;

/// A server whose errand list can stop answering.
class ErrandApi extends FakeApi {
  bool down = false;

  @override
  Future<List<Errand>> errands() async {
    if (down) throw ApiError(502, 'down');
    return [...myErrands];
  }
}

Errand errand(String id) => Errand(id, 'Looks at page $id', 'live', null);

/// A new key each time, like an app that was closed and started again.
Future<void> startApp(WidgetTester t, Api api) async {
  await t.pumpWidget(
    app(HomeScreen(key: UniqueKey(), api: api, onSignedOut: () {})),
  );
  await t.pumpAndSettle();
}

Future<void> openErrands(WidgetTester t) async {
  await t.tap(find.byTooltip('Errands'));
  await t.pumpAndSettle();
}

Future<void> goBack(WidgetTester t) async {
  Navigator.of(t.element(find.byType(WatchScreen))).pop();
  await t.pumpAndSettle();
}

int badgeNumber(WidgetTester t) => t
    .widget<SquareButton>(find.widgetWithIcon(SquareButton, Icons.checklist))
    .count;

void main() {
  setUp(() => KevinAvatar.live = false);

  testWidgets('opening the errands clears the number, also after a restart', (
    t,
  ) async {
    useSecureBox();
    final api = ErrandApi();
    await startApp(t, api);
    expect(badgeNumber(t), 1);

    await openErrands(t);
    await goBack(t);
    expect(badgeNumber(t), 0);

    await startApp(t, api);
    expect(badgeNumber(t), 0);
  });

  testWidgets('only an errand added later is counted', (t) async {
    useSecureBox();
    final api = ErrandApi();
    await startApp(t, api);
    await openErrands(t);
    await goBack(t);

    api.myErrands.add(errand('later'));
    await startApp(t, api);
    expect(badgeNumber(t), 1);
  });

  testWidgets('the number clears when the opened list does not load', (
    t,
  ) async {
    useSecureBox();
    final api = ErrandApi();
    await startApp(t, api);
    api.down = true;
    await openErrands(t);
    await goBack(t);
    api.down = false;
    await startApp(t, api);
    expect(badgeNumber(t), 0);
  });

  testWidgets('opening the errands offline keeps what was seen', (t) async {
    useSecureBox();
    await Store.setSeenErrands({'seen'});
    final api = ErrandApi()..down = true;
    await startApp(t, api);
    await openErrands(t);
    expect(await Store.seenErrands(), {'seen'});
  });

  test('an errand that is gone is forgotten', () async {
    useSecureBox();
    await markErrandsSeen([errand('a'), errand('b')]);
    await markErrandsSeen([errand('b')]);
    expect(await Store.seenErrands(), {'b'});
  });
}
