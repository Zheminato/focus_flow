import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/plans/r2/intake/plan_intake_panel.dart';
import 'package:focus_flow/features/plans/r2/intake/smart_intake_preference.dart';
import 'package:focus_flow/features/plans/r2/intake/smart_intake_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('preference persists across settings and fresh editor mounts', (
    tester,
  ) async {
    Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));
    await tester.pumpWidget(wrap(const R2SmartIntakeSettings()));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      true,
    );
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(await R2SmartIntakePreference.read(), false);

    var commits = 0;
    final editor = PlanIntakePanel(
      now: DateTime(2026, 12, 4),
      initialText: '明天下午三点写报告',
      onCommit: (_) async {
        commits++;
        return true;
      },
    );
    await tester.pumpWidget(wrap(editor));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('intake-raw')), findsNothing);
    expect(find.text('录入原文：明天下午三点写报告'), findsOneWidget);
    expect(find.text('写报告'), findsNothing);
    expect(commits, 0);

    await tester.tap(find.text('智能录入'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('intake-raw')), findsOneWidget);
    expect(find.text('写报告'), findsOneWidget);
    expect(await R2SmartIntakePreference.read(), false);
    expect(commits, 0);

    await tester.pumpWidget(wrap(const R2SmartIntakeSettings()));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      false,
    );
  });
}
