import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/app/navigation/app_destination.dart';
import 'package:focus_flow/app/navigation/main_shell.dart';
import 'package:focus_flow/app/state/app_scope.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/features/home/presentation/home_page.dart';
import 'package:focus_flow/features/home/presentation/widgets/focus_goal_sheet.dart';
import 'package:focus_flow/features/home/presentation/widgets/today_completion_card.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const tasks = ValueKey('windows-home-today');
const summary = ValueKey('windows-home-summary');

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  for (final width in [1440.0, 700.0, 450.0]) {
    testWidgets('Windows home prioritizes today with no duplicates at $width', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 820);
      addTearDown(t.view.reset);
      final day = DateTime(2026, 12, 4);
      final state = AppState.withRepositories(
        taskRepository: InMemoryTaskRepository([]),
        noteRepository: InMemoryNoteRepository([]),
        now: day,
      );
      final copy = CopyController();
      addTearDown(state.dispose);
      addTearDown(copy.dispose);
      for (var i = 0; i < (width == 1440 ? 10 : 2); i++) {
        state.addPlan(title: '样例计划 $i', at: DateTime(2026, 12, 4, 8 + i));
      }
      var destination = -1;
      await t.pumpWidget(
        CopyScope(
          controller: copy,
          child: AppScope(
            state: state,
            child: MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(width == 1440 ? 1 : 1.55),
                ),
                child: child!,
              ),
              home: MainShellScope(
                onSelect: (index) => destination = index,
                child: const Scaffold(body: HomePage()),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(summary), findsOneWidget);
      final inlineToggle = find.byKey(const ValueKey('home-inline-toggle'));
      expect(inlineToggle, findsOneWidget);
      expect(find.byTooltip('添加计划'), findsOneWidget);
      expect(find.text('用一句话描述计划'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-r2-intake')), findsNothing);
      final taskPos = t.getTopLeft(find.byKey(tasks));
      final summaryPos = t.getTopLeft(find.byKey(summary));
      if (width == 1440) {
        expect(taskPos.dx, lessThan(summaryPos.dx));
        expect(taskPos.dy, summaryPos.dy);
      } else {
        expect(taskPos.dx, summaryPos.dx);
        expect(taskPos.dy, lessThan(summaryPos.dy));
      }
      expect(find.byType(TodayCompletionCard), findsNothing);
      await t.tap(find.byType(Checkbox).first);
      await t.pumpAndSettle();
      expect(state.doneTodayPlanCount, 1);
      final viewAll = find.descendant(
        of: find.byKey(tasks),
        matching: find.byType(TextButton),
      );
      await t.tap(viewAll);
      expect(destination, AppDestination.plans.index);
      if (width == 1440) {
        // Completed rows now move into the expanded section below pending work.
        await t.pump(const Duration(seconds: 3));
        await t.pumpAndSettle();
        final completed = find.text('样例计划 0');
        await t.ensureVisible(completed);
        await t.tap(completed);
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField).first, '首页已修改');
        await t.tap(find.byType(FilledButton).last);
        await t.pumpAndSettle();
        expect(state.todayPlans.first.title, '首页已修改');

        final second = state.todayPlans[1];
        final row = find.byKey(ValueKey(second.id));
        await t.tap(find.descendant(of: row, matching: find.byTooltip('任务操作')));
        await t.pumpAndSettle();
        await t.tap(find.text('改到明天'));
        await t.pumpAndSettle();
        expect(state.planById(second.id)?.at, DateTime(2026, 12, 5, 9));

        final pending = state.todayPlans[1];
        await t.tap(
          find.descendant(
            of: find.byKey(ValueKey(pending.id)),
            matching: find.byTooltip('任务操作'),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('放弃'));
        await t.pumpAndSettle();
        expect(state.planById(pending.id)?.status, PlanStatus.abandoned);

        final focusGoal = find.byKey(
          const ValueKey('windows-home-edit-focus-goal'),
        );
        await t.ensureVisible(focusGoal);
        await t.tap(focusGoal);
        await t.pumpAndSettle();
        expect(find.byType(FocusGoalSheet), findsOneWidget);
        expect(t.takeException(), isNull);
      }
      expect(t.takeException(), isNull);
    }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
  }
}
