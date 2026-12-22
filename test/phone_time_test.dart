// Times follow the phone's own setting: 12-hour or 24-hour.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/errands.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/settings.dart';
import 'package:material_ui/material_ui.dart';

import 'screens_test.dart' show FakeApi, app, fakePhoneStorage;

void main() {
  setUp(() => KevinAvatar.live = false);

  /// The app on a phone set to 24-hour times, or to 12-hour times.
  Widget onPhone(Widget screen, {required bool use24Hours}) => app(
    Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(alwaysUse24HourFormat: use24Hours),
        child: screen,
      ),
    ),
  );

  Future<void> openDiary(WidgetTester t, {required bool use24Hours}) async {
    await t.pumpWidget(
      onPhone(
        ActivityScreen(api: FakeApi(), onSignedOut: () {}, visible: true),
        use24Hours: use24Hours,
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> openQuietHours(
    WidgetTester t, {
    required bool use24Hours,
  }) async {
    fakePhoneStorage(t);
    await t.pumpWidget(
      onPhone(
        SettingsScreen(api: FakeApi(), onSignedOut: () {}),
        use24Hours: use24Hours,
      ),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.textContaining('Kevin does not buzz'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }

  testWidgets('a 12-hour phone shows AM and PM', (t) async {
    await openDiary(t, use24Hours: false);
    expect(find.text('2026-11-14 9:05 AM'), findsOneWidget);
    await openQuietHours(t, use24Hours: false);
    expect(find.textContaining('from 10:00 PM to 7:00 AM'), findsOneWidget);
  });

  testWidgets('a 24-hour phone shows 24-hour times', (t) async {
    await openDiary(t, use24Hours: true);
    expect(find.text('2026-11-14 09:05'), findsOneWidget);
    await openQuietHours(t, use24Hours: true);
    expect(find.textContaining('from 22:00 to 07:00'), findsOneWidget);
  });
}
