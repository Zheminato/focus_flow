import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_plan_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_timer_group_repository.dart';
import 'package:focus_flow/features/tasks/presentation/widgets/task_card.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_editor_sheet.dart';
import 'package:focus_flow/features/tasks/presentation/widgets/timer_guide_card.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:focus_flow/shared/models/task_timer_config.dart';
import 'package:focus_flow/shared/models/timer_group.dart';

import 'support/fake_clock.dart';

/// V0.6.0 计时页与计时集页的交互：引导卡、长按多选删除、重复添加、醒目删除入口。
void main() {
  late TimerController timer;
  late AppState state;

  TaskItem task(String id, String title) => TaskItem(
    id: id,
    title: title,
    createdAt: DateTime(2026, 12, 1, 9).add(Duration(minutes: id.hashCode % 60)),
    timerConfig: const TaskTimerConfig(
      mode: TimerMode.countdown,
      countdownMinutes: 25,
    ),
  );

  Future<void> pumpApp(
    WidgetTester tester, {
    List<TaskItem> tasks = const <TaskItem>[],
    List<TimerGroup> groups = const <TimerGroup>[],
    bool loadGuide = true,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    timer = TimerController(clock: FakeClock(DateTime(2026, 12, 2, 9)));
    state = AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(<TaskItem>[...tasks]),
      noteRepository: InMemoryNoteRepository(),
      planRepository: InMemoryPlanRepository(),
      timerGroupRepository: InMemoryTimerGroupRepository(<TimerGroup>[...groups]),
      now: DateTime(2026, 12, 2, 9),
    );
    if (loadGuide) {
      await state.loadGuideState();
    }
    addTearDown(timer.dispose);
    addTearDown(state.dispose);

    tester.view.physicalSize = const Size(420, 1700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      FocusFlowApp(timerController: timer, appState: state),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('计时'),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('首次引导', () {
    testWidgets('新装机显示引导卡，点「知道了」收起', (WidgetTester tester) async {
      await pumpApp(tester);

      expect(find.byType(TimerGuideCard), findsOneWidget);
      expect(find.text('开始第一段专注'), findsOneWidget);

      await tester.tap(find.text('知道了'));
      await tester.pumpAndSettle();

      expect(find.byType(TimerGuideCard), findsNothing);
      expect(state.shouldShowGuide, isFalse);
    });

    testWidgets('引导卡不是伪造的计时记录，不会被当成一条计时项', (
      WidgetTester tester,
    ) async {
      await pumpApp(tester);

      expect(find.byType(TimerGuideCard), findsOneWidget);
      expect(find.byType(TaskCard), findsNothing);
      expect(state.tasks, isEmpty);
      expect(state.stats.todaySeconds, 0);
    });

    testWidgets('建了第一条自己的计时项后引导自动消失', (WidgetTester tester) async {
      await pumpApp(tester);
      expect(find.byType(TimerGuideCard), findsOneWidget);

      await tester.tap(find.text('新建计时项'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '背单词');
      await tester.tap(find.widgetWithText(FilledButton, '创建'));
      await tester.pumpAndSettle();

      expect(find.byType(TimerGuideCard), findsNothing);
      expect(find.text('背单词'), findsOneWidget);
    });

    testWidgets('已有自己的计时项时不显示引导', (WidgetTester tester) async {
      await pumpApp(tester, tasks: <TaskItem>[task('t1', '读论文')]);
      expect(find.byType(TimerGuideCard), findsNothing);
    });
  });

  group('计时项长按多选删除', () {
    testWidgets('长按进入多选，顶部显示已选数量', (WidgetTester tester) async {
      await pumpApp(
        tester,
        tasks: <TaskItem>[task('t1', '读论文'), task('t2', '写周报')],
      );

      await tester.longPress(find.text('读论文'));
      await tester.pumpAndSettle();

      expect(find.text('已选 1 项'), findsOneWidget);
      // 多选时不再显示每张卡的「开始」
      expect(find.text('开始'), findsNothing);
    });

    testWidgets('多选时点其它卡片继续勾选', (WidgetTester tester) async {
      await pumpApp(
        tester,
        tasks: <TaskItem>[task('t1', '读论文'), task('t2', '写周报')],
      );

      await tester.longPress(find.text('读论文'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('写周报'));
      await tester.pumpAndSettle();

      expect(find.text('已选 2 项'), findsOneWidget);
    });

    testWidgets('确认后一起删掉，并把计时集里的引用摘掉', (WidgetTester tester) async {
      await pumpApp(
        tester,
        tasks: <TaskItem>[task('t1', '读论文'), task('t2', '写周报')],
        groups: <TimerGroup>[
          TimerGroup(
            id: 'g1',
            title: '晨间',
            taskIds: const <String>['t1', 't2'],
            createdAt: DateTime(2026, 12, 1),
          ),
        ],
      );

      await tester.longPress(find.text('读论文'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('写周报'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await tester.pumpAndSettle();

      expect(find.text('删除选中的 2 项？'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '删除').last);
      await tester.pumpAndSettle();

      expect(state.tasks, isEmpty);
      expect(find.text('已删除 2 项'), findsOneWidget);
      expect(state.timerGroupById('g1')!.taskIds, isEmpty);
      expect(find.byType(TimerGuideCard), findsNothing);
    });

    testWidgets('取消时什么都不变', (WidgetTester tester) async {
      await pumpApp(
        tester,
        tasks: <TaskItem>[task('t1', '读论文'), task('t2', '写周报')],
      );

      await tester.longPress(find.text('读论文'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '取消').last);
      await tester.pumpAndSettle();

      // 对话框关了，多选还在
      expect(state.tasks.length, 2);
      expect(find.text('已选 1 项'), findsOneWidget);
    });

    testWidgets('点取消退出多选，恢复「开始」按钮', (WidgetTester tester) async {
      await pumpApp(tester, tasks: <TaskItem>[task('t1', '读论文')]);

      await tester.longPress(find.text('读论文'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();

      expect(find.text('已选 1 项'), findsNothing);
      expect(find.text('开始'), findsOneWidget);
    });
  });

  group('计时集', () {
    Future<void> openGroups(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.playlist_play_rounded).first);
      await tester.pumpAndSettle();
    }

    testWidgets('长按计时集可多选删除，只删分组不删计时项', (WidgetTester tester) async {
      await pumpApp(
        tester,
        tasks: <TaskItem>[task('t1', '读论文')],
        groups: <TimerGroup>[
          TimerGroup(
            id: 'g1',
            title: '晨间',
            taskIds: const <String>['t1'],
            createdAt: DateTime(2026, 12, 1),
          ),
          TimerGroup(
            id: 'g2',
            title: '晚间',
            taskIds: const <String>['t1'],
            createdAt: DateTime(2026, 12, 1, 20),
          ),
        ],
      );
      await openGroups(tester);

      await tester.longPress(find.text('晨间'));
      await tester.pumpAndSettle();
      expect(find.text('已选 1 个计时集'), findsOneWidget);

      await tester.tap(find.text('晚间'));
      await tester.pumpAndSettle();
      expect(find.text('已选 2 个计时集'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '删除').last);
      await tester.pumpAndSettle();

      expect(state.timerGroups, isEmpty);
      expect(state.tasks.length, 1, reason: '只删分组，计时项保留');
      expect(find.text('已删除 2 个计时集'), findsOneWidget);
    });

    testWidgets('编辑器底部的删除入口是整宽按钮，文案明确', (WidgetTester tester) async {
      await pumpApp(
        tester,
        tasks: <TaskItem>[task('t1', '读论文')],
        groups: <TimerGroup>[
          TimerGroup(
            id: 'g1',
            title: '晨间',
            taskIds: const <String>['t1'],
            createdAt: DateTime(2026, 12, 1),
          ),
        ],
      );
      await openGroups(tester);

      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await tester.pumpAndSettle();

      final Finder deleteButton = find.widgetWithText(
        OutlinedButton,
        '删除这个计时集',
      );
      expect(deleteButton, findsOneWidget);

      // 整宽：按钮宽度接近页面可用宽度
      final double width = tester.getSize(deleteButton).width;
      expect(width, greaterThan(300));

      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '删除').last);
      await tester.pumpAndSettle();

      expect(state.timerGroups, isEmpty);
      expect(find.text('计时集已删除。'), findsOneWidget);
    });

    testWidgets('同一计时项可以重复添加进一组', (WidgetTester tester) async {
      await pumpApp(
        tester,
        tasks: <TaskItem>[task('t1', '读论文')],
        groups: <TimerGroup>[
          TimerGroup(
            id: 'g1',
            title: '晨间',
            taskIds: const <String>['t1'],
            createdAt: DateTime(2026, 12, 1),
          ),
        ],
      );
      await openGroups(tester);

      await tester.tap(find.byTooltip('添加计时项'));
      await tester.pumpAndSettle();

      // 已经在组里的「读论文」仍然出现在候选里
      expect(find.text('读论文'), findsWidgets);
      await tester.tap(find.text('读论文').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '确定'));
      await tester.pumpAndSettle();

      expect(state.timerGroupById('g1')!.taskIds, <String>['t1', 't1']);
    });
  });

  group('收集箱转计划', () {
    testWidgets('弹出的计划弹窗里「要做什么」已填好且可编辑', (WidgetTester tester) async {
      await pumpApp(tester);

      await tester.tap(
        find.descendant(
          of: find.byType(FloatingNavBar),
          matching: find.text('收集箱'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '想学高数');
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('转为计划'));
      await tester.pumpAndSettle();

      expect(find.text('添加计划'), findsWidgets);
      // 弹窗里的第一个输入框是「要做什么」，不是背景里收集箱的输入框
      final Finder sheetTitle = find
          .descendant(
            of: find.byType(PlanEditorSheet),
            matching: find.byType(TextField),
          )
          .first;
      final TextField titleField = tester.widget<TextField>(sheetTitle);
      expect(titleField.controller?.text, '想学高数');
      // 可以改：改成别的再提交，落地的是新标题
      await tester.enterText(sheetTitle, '想学高数与线代');
      await tester.tap(
        find.descendant(
          of: find.byType(PlanEditorSheet),
          matching: find.byType(FilledButton),
        ),
      );
      await tester.pumpAndSettle();

      expect(state.notes, isEmpty);
      expect(
        state.plansOn(DateTime(2026, 12, 2)).single.title,
        '想学高数与线代',
      );
    });
  });
}
