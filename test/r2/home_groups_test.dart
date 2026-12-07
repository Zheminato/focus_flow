import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/app/state/app_scope.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/features/home/presentation/home_page.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final today = DateTime(2026, 12, 4);
final noon = DateTime(2026, 12, 4, 12);
const desktop = TargetPlatformVariant({TargetPlatform.windows});

AppState harness() => AppState.withRepositories(
  taskRepository: InMemoryTaskRepository([]),
  noteRepository: InMemoryNoteRepository([]),
  now: today,
);

Future<void> mount(
  WidgetTester t,
  AppState state, {
  double width = 1250,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 950);
  addTearDown(t.view.reset);
  addTearDown(state.dispose);
  final copy = CopyController();
  addTearDown(copy.dispose);
  await t.pumpWidget(
    CopyScope(
      controller: copy,
      child: AppScope(
        state: state,
        child: MaterialApp(
          home: Scaffold(body: HomePage(now: () => noon)),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'R2 Home shortcut focuses the smart field and preserves draft on Escape',
    (t) async {
      final state = harness();
      const text = '明天上午10点阅读中文资料';
      await mount(t, state);
      final toggle = find.byKey(const ValueKey('home-inline-toggle'));
      final raw = find.byKey(const ValueKey('intake-raw'));
      expect(raw, findsNothing);
      await t.ensureVisible(toggle);
      await t.tap(toggle);
      await t.pumpAndSettle();
      final editable = find.descendant(
        of: raw,
        matching: find.byType(EditableText),
      );
      expect(t.widget<EditableText>(editable).focusNode.hasFocus, isTrue);
      await t.enterText(raw, text);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(raw, findsNothing);
      expect(state.todayPlans, isEmpty);
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(raw).controller?.text, text);
      expect(state.todayPlans, isEmpty);
    },
    variant: desktop,
    skip:
        !Platform.isWindows ||
        Platform.environment['FOCUSFLOW_TEST_MODE'] != '1' ||
        Platform.environment['FOCUSFLOW_R2_PREVIEW'] != '1',
  );
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'Groups separate unfinished prior schedule from real deadline expiry',
    (t) async {
      final state = harness();
      state.addPlan(title: '今天要做', at: noon);
      state.addPlan(title: '今天已做', at: noon);
      state.addPlan(title: '今天放弃了', at: noon);
      state.addPlan(
        title: '昨天计划并未超期',
        at: DateTime(2026, 12, 3, 9),
        schedule: PlanSchedule.deadline,
        deadline: DateTime(2026, 12, 5),
      );
      state.addPlan(
        title: '今天截止已过',
        at: DateTime(2026, 12, 4, 10),
        schedule: PlanSchedule.deadline,
        deadline: DateTime(2026, 12, 4, 11),
        deadlineHasTime: true,
      );
      state.addPlan(
        title: '明天安排今天已逾期',
        at: DateTime(2026, 12, 4, 10),
        schedule: PlanSchedule.deadline,
        deadline: DateTime(2026, 12, 4, 11),
        deadlineHasTime: true,
      );
      final rescheduled = state.todayPlans.firstWhere(
        (p) => p.title == '明天安排今天已逾期',
      );
      expect(
        state.reschedulePlan(rescheduled.id, DateTime(2026, 12, 5)),
        isTrue,
      );
      final plans = state.todayPlans;
      state.setPlanStatus(
        plans.firstWhere((p) => p.title == '今天已做').id,
        PlanStatus.completed,
      );
      state.setPlanStatus(
        plans.firstWhere((p) => p.title == '今天放弃了').id,
        PlanStatus.abandoned,
      );
      await mount(t, state);
      expect(find.text('今天要做'), findsOneWidget);
      expect(find.text('今天已做'), findsOneWidget);
      expect(find.text('今天截止已过'), findsOneWidget);
      expect(find.text('明天安排今天已逾期'), findsOneWidget);
      expect(find.text('已逾期 · 硬截止已过 · 2'), findsOneWidget);
      expect(find.text('往期未完成 · 1'), findsOneWidget);
      expect(find.text('昨天计划并未超期'), findsNothing);
      expect(find.text('今天放弃了'), findsNothing);
      expect(state.todayPlanCount, 3);
      await t.tap(find.text('往期未完成 · 1'));
      await t.pumpAndSettle();
      expect(find.text('昨天计划并未超期'), findsOneWidget);
      await t.tap(find.text('今日已放弃 · 1'));
      await t.pumpAndSettle();
      expect(find.text('今天放弃了'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
    variant: desktop,
  );

  testWidgets(
    'Same-width and resize preserve Escape draft, adds repeatedly only after save',
    (t) async {
      final state = harness();
      await mount(t, state, width: 1280);
      final toggle = find.byKey(const ValueKey('home-inline-toggle'));
      final title = find.byKey(const ValueKey('home-inline-title'));
      final save = find.byKey(const ValueKey('home-inline-save'));
      Future<void> tap(Finder target) async {
        await t.ensureVisible(target);
        await t.tap(target);
        await t.pumpAndSettle();
      }

      await tap(toggle);
      expect(find.byKey(const ValueKey('home-inline-date')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-inline-time')), findsOneWidget);
      await tap(save);
      expect(find.text('请输入计划标题'), findsOneWidget);
      expect(state.todayPlans, isEmpty);

      await t.enterText(title, '保留未保存内容');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(title, findsNothing);
      expect(state.todayPlans, isEmpty);
      t.view.physicalSize = const Size(450, 950);
      await t.pumpAndSettle();
      await tap(toggle);
      expect(t.widget<TextField>(title).controller?.text, '保留未保存内容');
      await tap(save);
      expect(state.todayPlans.single.title, '保留未保存内容');
      expect(state.todayPlans.single.at, DateTime(2026, 12, 4, 13));
      expect(t.widget<TextField>(title).controller?.text, isEmpty);
      await t.enterText(title, '连续添加第二项');
      await tap(save);
      expect(state.todayPlans, hasLength(2));
      expect(t.takeException(), isNull);
    },
    variant: desktop,
  );
}
