import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/app/state/app_scope.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/features/plans/presentation/plans_page.dart';

void main() {
  testWidgets('Today shows overdue with direct checkbox and tomorrow action', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(645, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final today = DateUtils.dateOnly(DateTime.now());
    DateTime at(int offset, int hour) =>
        DateTime(today.year, today.month, today.day + offset, hour);
    final state = AppState.demo(now: today);
    final overdue = state.createPlan(
      title: '待办整合测试：过去两天且硬截止已过',
      at: at(-2, 11),
      schedule: PlanSchedule.deadline,
      deadline: at(-2, 16),
      deadlineHasTime: true,
    )!;
    final older = state.createPlan(title: '仅往期未完成', at: at(-3, 11))!;
    final item = state.createPlan(title: '待办整合测试：今天完成', at: at(0, 18))!;
    final copy = CopyController();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: CopyScope(
          controller: copy,
          child: MaterialApp(
            theme: ThemeData(platform: TargetPlatform.windows),
            home: const Scaffold(body: PlansPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '今日待办'));
    await tester.pumpAndSettle();
    expect(find.text('逾期未处理'), findsOneWidget);
    expect(find.text('往期未完成 1'), findsOneWidget);
    expect(find.text(older.title), findsNothing);
    expect(state.overduePendingPlans.map((p) => p.id), [overdue.id]);
    Finder inRow(String id, Finder f) => find.descendant(
      of: find.byKey(ValueKey('today-plan-' + id)),
      matching: f,
    );
    final more = inRow(overdue.id, find.byTooltip('任务操作'));
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('改到明天'));
    await tester.pumpAndSettle();
    expect(find.text('安排会超过截止时间'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(state.planById(overdue.id)?.at, at(-2, 11));
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('改到明天'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('仍然调整'));
    await tester.pumpAndSettle();
    expect(state.planById(overdue.id)?.at, at(1, 11));
    expect(state.planById(overdue.id)?.deadline, at(-2, 16));
    final check = inRow(item.id, find.byType(Checkbox));
    await tester.ensureVisible(check);
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(state.planById(item.id)?.status, PlanStatus.completed);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
    copy.dispose();
  }, skip: !Platform.isWindows);
}
