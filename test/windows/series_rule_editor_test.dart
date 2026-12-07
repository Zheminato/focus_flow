import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_quick_actions.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/features/plans/r2/recurrence/recurrence_engine.dart';
import 'package:focus_flow/features/plans/presentation/widgets/series_rule_editor.dart';

void main() {
  testWidgets(
    'rule editor blocks invalid month end until a legal date is chosen',
    (tester) async {
      final at = DateTime(2026, 12, 4, 9);
      SeriesRuleChoice? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showSeriesRuleEditor(
                    context,
                    initial: RecurrenceRule(
                      frequency: RecurrenceFrequency.monthly,
                      monthlyPattern: MonthlyPattern.lastDay,
                      count: 3,
                    ),
                    at: at,
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final apply = find.widgetWithText(FilledButton, '应用规则');
      expect(tester.widget<FilledButton>(apply).onPressed, isNull);
      final option = find.widgetWithText(ActionChip, '2026年12月31日');
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(apply).onPressed, isNotNull);
      expect(
        find.textContaining('预览：2026年12月31日、2027年1月31日、2027年2月28日'),
        findsOneWidget,
      );
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(result?.at, DateTime(2026, 12, 31, 9));
      expect(result?.rule.count, 3);
    },
  );
  testWidgets('desktop snackbar restores a skipped occurrence', (tester) async {
    final at = DateTime(2026, 12, 4, 9);
    final state = AppState.demo(now: at);
    addTearDown(state.dispose);
    final series = state.createPlan(
      title: 'Undo repeat',
      at: at,
      schedule: PlanSchedule.daily,
    )!;
    final id = PlanEntry.occurrenceId(series.id, at);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  skipPlannerOccurrenceWithUndo(context, state, id),
              child: const Text('Skip fixture'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Skip fixture'));
    await tester.pumpAndSettle();
    expect(find.text('已跳过本次'), findsOneWidget);
    expect(state.planById(id), isNull);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(state.planById(id)?.status, PlanStatus.pending);
  });
}
