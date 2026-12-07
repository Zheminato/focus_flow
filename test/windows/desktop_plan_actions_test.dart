import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_deadline_warning.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_editor_sheet.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_quick_actions.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:material_ui/material_ui.dart';

final at = DateTime(2026, 12, 4, 10, 30);

Future<void> _open(
  WidgetTester t, {
  PlanEntry? plan,
  ValueChanged<PlanEditorResult>? onSave,
  Future<bool> Function(PlanStatus)? onStatus,
  Future<bool> Function()? onPostpone,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(370, 680);
  addTearDown(t.view.reset);
  final copy = CopyController();
  addTearDown(copy.dispose);
  await t.pumpWidget(
    CopyScope(
      controller: copy,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => PlanEditorSheet(
                    initialDay: at,
                    initialAt: at,
                    initialPlan: plan,
                    onSubmit: onSave ?? (_) {},
                    onStatus: onStatus,
                    onPostpone: onPostpone,
                  ),
                );
              },
              child: const Text('打开编辑'),
            ),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('打开编辑'));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('existing plan opens with its category and can clear it', (t) async {
    PlanEditorResult? saved;
    final plan = PlanEntry(
      id: 'category-edit',
      title: 'Plan',
      at: at,
      createdAt: at,
      quadrant: Quadrant.urgentImportant,
    );
    await _open(t, plan: plan, onSave: (result) => saved = result);
    final row = find.byKey(const ValueKey('plan-quadrant-picker'));
    expect(find.descendant(of: row, matching: find.text(Quadrant.urgentImportant.label)), findsOneWidget);
    await _tap(t, row);
    expect(find.byType(SimpleDialogOption), findsNWidgets(5));
    await _tap(t, find.byKey(const ValueKey('plan-quadrant-unclassified')));
    expect(find.descendant(of: row, matching: find.text(Quadrant.unclassified.label)), findsOneWidget);
    await _tap(t, find.byType(FilledButton));
    expect(saved?.quadrant, Quadrant.unclassified);
    expect(saved?.at, at);
  });
  testWidgets(
    'Quick menu tomorrow uses real reference day not old scheduled day',
    (t) async {
      DateTime? movedTo;
      PlanStatus? changed;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlanQuickActions(
              plan: PlanEntry(
                id: 'old',
                title: '旧任务',
                at: DateTime(2025, 12, 1, 14),
                createdAt: at,
              ),
              today: DateTime(2026, 12, 31, 13),
              onStatus: (status) => changed = status,
              onReschedule: (value) => movedTo = value,
            ),
          ),
        ),
      );
      await _tap(t, find.byTooltip('任务操作'));
      await _tap(t, find.text('改到明天'));
      expect(movedTo, DateTime(2027, 1, 1));
      await _tap(t, find.byType(Checkbox));
      expect(changed, PlanStatus.completed);
    },
  );

  testWidgets(
    'Collision choices never silently merge and preserve midnight deadlines',
    (t) async {
      PlanRescheduleChoice? result;
      final plan = PlanEntry(
        id: 'occ',
        title: '重复任务',
        at: at,
        createdAt: at,
        schedule: PlanSchedule.daily,
        deadline: DateTime(2026, 12, 5),
        deadlineHasTime: true,
        seriesId: 'master',
        occurrenceDay: DateUtils.dateOnly(at),
      );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    result = await showPlannerRescheduleChoice(
                      context,
                      plan: plan,
                      target: DateTime(2026, 12, 5),
                      conflicts: [plan.copyWith(id: 'other')],
                    ),
                child: const Text('调整'),
              ),
            ),
          ),
        ),
      );
      await _tap(t, find.text('调整'));
      expect(find.textContaining('00:00'), findsOneWidget);
      await _tap(t, find.text('保留两次'));
      expect(result, PlanRescheduleChoice.keepBoth);
      await _tap(t, find.text('调整'));
      await _tap(t, find.text('跳过本次'));
      expect(result, PlanRescheduleChoice.skipOccurrence);
    },
  );

  testWidgets(
    'Deadline is optional and its date defaults independently of the planned time',
    (t) async {
      PlanEditorResult? value;
      await _open(t, onSave: (result) => value = result);
      await t.enterText(find.byType(TextField).first, '交报告');
      await _tap(t, find.byKey(const ValueKey('plan-deadline-toggle')));
      await _tap(t, find.byKey(const ValueKey('plan-deadline-picker')));
      final accept = find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.text('OK'),
      );
      await _tap(t, accept);
      await _tap(t, find.byType(FilledButton).last);
      expect(value?.schedule, PlanSchedule.deadline);
      expect(value?.at, at);
      expect(value?.deadline, DateUtils.dateOnly(at));
      expect(value?.deadlineHasTime, isFalse);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'A narrow editor supports daily recurrence with a separate deadline and time',
    (t) async {
      PlanEditorResult? value;
      await _open(t, onSave: (result) => value = result);
      await t.enterText(find.byType(TextField).first, '复习');
      await _tap(t, find.byKey(const ValueKey('plan-repeat-toggle')));
      await _tap(t, find.byKey(const ValueKey('plan-deadline-toggle')));
      await _tap(t, find.byKey(const ValueKey('plan-deadline-time')));
      await _tap(
        t,
        find.descendant(
          of: find.byType(TimePickerDialog),
          matching: find.text('OK'),
        ),
      );
      expect(find.text('开始日期'), findsOneWidget);
      await _tap(t, find.byType(FilledButton).last);
      expect(value?.schedule, PlanSchedule.daily);
      expect(value?.deadline, at);
      expect(value?.deadlineHasTime, isTrue);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Unfinished actions are visible; postponement can cancel; abandonment is explicit',
    (t) async {
      var attempted = 0;
      PlanStatus? status;
      final sample = PlanEntry(
        id: 'fake',
        title: '合成记录',
        at: at,
        createdAt: at,
      );
      await _open(
        t,
        plan: sample,
        onStatus: (changed) async {
          status = changed;
          return true;
        },
        onPostpone: () async {
          attempted++;
          return false;
        },
      );
      expect(find.text('当前状态：未完成'), findsOneWidget);
      expect(find.text('标记完成'), findsOneWidget);
      await _tap(t, find.byKey(const ValueKey('plan-action-postpone')));
      expect(attempted, 1);
      expect(find.text('当前状态：未完成'), findsOneWidget);
      await _tap(t, find.byKey(const ValueKey('plan-action-abandon')));
      expect(status, PlanStatus.abandoned);
      expect(find.text('当前状态：未完成'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Abandoned tasks can reopen and do not show postpone until recovered',
    (t) async {
      PlanStatus? status;
      final sample = PlanEntry(
        id: 'fake',
        title: '待恢复',
        at: at,
        createdAt: at,
        status: PlanStatus.abandoned,
      );
      await _open(
        t,
        plan: sample,
        onStatus: (changed) async {
          status = changed;
          return true;
        },
        onPostpone: () async => true,
      );
      expect(find.text('当前状态：已放弃'), findsOneWidget);
      expect(find.text('顺延至下一天'), findsNothing);
      await _tap(t, find.byKey(const ValueKey('plan-action-completion')));
      expect(status, PlanStatus.pending);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Crossing a deadline requires approval and does not change it', (
    t,
  ) async {
    final deadline = DateUtils.dateOnly(at);
    final plan = PlanEntry(
      id: 'fake',
      title: '逾期安排',
      at: at,
      createdAt: at,
      schedule: PlanSchedule.deadline,
      deadline: deadline,
    );
    final moved = DateTime(at.year, at.month, at.day + 1, at.hour, at.minute);
    bool? accepted;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                accepted = await confirmPlanDatePastDeadline(
                  context,
                  plan,
                  moved,
                );
              },
              child: const Text('测试截止日期'),
            ),
          ),
        ),
      ),
    );
    await _tap(t, find.text('测试截止日期'));
    expect(find.text('安排会超过截止日期'), findsOneWidget);
    expect(find.textContaining('不变'), findsOneWidget);
    await _tap(t, find.text('取消'));
    expect(accepted, isFalse);
    await _tap(t, find.text('测试截止日期'));
    await _tap(t, find.text('继续改期'));
    expect(accepted, isTrue);
    expect(plan.deadline, deadline);
  });
}
