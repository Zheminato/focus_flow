import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/tasks/presentation/widgets/task_card.dart';
import 'package:focus_flow/features/tasks/presentation/widgets/task_editor_sheet.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:focus_flow/shared/models/task_timer_config.dart';

import 'support/fake_clock.dart';

/// 待办卡片与编辑弹窗的界面测试。
void main() {
  late FakeClock clock;
  late TimerController timer;
  late AppState state;

  Future<void> pumpApp(WidgetTester tester) async {
    clock = FakeClock();
    timer = TimerController(clock: clock);
    state = AppState.demo(now: DateTime(2026, 12, 1, 9));
    addTearDown(timer.dispose);
    addTearDown(state.dispose);

    tester.view.physicalSize = const Size(420, 1700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      FocusFlowApp(timerController: timer, appState: state),
    );
    await tester.pumpAndSettle();
  }

  Finder navItem(String label) => find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text(label),
      );

  Future<void> goToTasks(WidgetTester tester) async {
    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();
  }

  testWidgets('卡片展示计时模式，默认是正计时', (WidgetTester tester) async {
    await pumpApp(tester);
    await goToTasks(tester);

    // 第一条待办是正计时：信息行只有模式名，没有时长
    expect(
      find.descendant(
        of: find.byType(TaskCard).first,
        matching: find.text('正计时'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('点卡片打开编辑界面，改完即时刷新', (WidgetTester tester) async {
    await pumpApp(tester);
    await goToTasks(tester);

    // V0.6.0 起长按用于多选删除，编辑改由轻点卡片打开
    final TaskItem target = state.tasks.first;
    await tester.tap(find.text(target.title));
    await tester.pumpAndSettle();

    expect(find.byType(TaskEditorSheet), findsOneWidget);

    // 切到倒计时，把时长改成 45
    await tester.tap(find.text('倒计时').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '45');
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.byType(TaskEditorSheet), findsNothing);
    expect(find.text('倒计时 · 45 分钟'), findsWidgets);

    final TaskItem? updated = state.taskById(target.id);
    expect(updated!.timerConfig.mode, TimerMode.countdown);
    expect(updated.timerConfig.countdownMinutes, 45);
    // 编辑不影响 id 与完成状态
    expect(updated.id, target.id);
    expect(updated.isDone, target.isDone);
  });

  testWidgets('时长越界时给出范围提示且不保存', (WidgetTester tester) async {
    await pumpApp(tester);
    await goToTasks(tester);

    final TaskItem target = state.tasks.first;
    await tester.tap(find.text(target.title));
    await tester.pumpAndSettle();

    await tester.tap(find.text('倒计时').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '0');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.byType(TaskEditorSheet), findsOneWidget);
    expect(find.text('请填 1 到 1440 之间的整数'), findsOneWidget);
    expect(state.taskById(target.id)!.timerConfig.mode, TimerMode.stopwatch);
  });

  testWidgets('新建待办时可以直接选番茄钟并配参数', (WidgetTester tester) async {
    await pumpApp(tester);
    await goToTasks(tester);

    await tester.tap(find.text('新建计时项'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '背单词');
    await tester.tap(find.text('番茄钟').last);
    await tester.pumpAndSettle();

    // 五个参数：专注 1 分钟、短休息 1 分钟、长休息 2 分钟、每 2 轮长休息、共 2 轮
    final List<String> values = <String>['1', '1', '2', '2', '2'];
    final Finder fields = find.descendant(
      of: find.byType(TaskEditorSheet),
      matching: find.byType(TextField),
    );
    // 第 0 个是标题
    for (int i = 0; i < values.length; i++) {
      await tester.enterText(fields.at(i + 1), values[i]);
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();

    final TaskItem? created = state.tasks
        .where((TaskItem t) => t.title == '背单词')
        .firstOrNull;
    expect(created, isNotNull);
    expect(created!.timerConfig.mode, TimerMode.pomodoro);
    expect(created.timerConfig.focusMinutes, 1);
    expect(created.timerConfig.shortBreakMinutes, 1);
    expect(created.timerConfig.longBreakMinutes, 2);
    expect(created.timerConfig.longBreakInterval, 2);
    expect(created.timerConfig.targetFocusRounds, 2);
  });

  testWidgets('点卡片上的开始按钮，按该待办的配置启动计时', (WidgetTester tester) async {
    await pumpApp(tester);
    await goToTasks(tester);

    // 先把第一条改成 30 分钟倒计时
    final TaskItem target = state.tasks.first;
    state.updateTask(
      target.id,
      timerConfig: const TaskTimerConfig(
        mode: TimerMode.countdown,
        countdownMinutes: 30,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('开始').first);
    await tester.pumpAndSettle();

    expect(timer.state.taskId, target.id);
    expect(timer.state.mode, TimerMode.countdown);
    expect(timer.state.targetSeconds, 30 * 60);
  });

  testWidgets('已有计时在跑时，再点别的任务开始会被拦住', (WidgetTester tester) async {
    await pumpApp(tester);
    // 已完成的卡片不显示可用的开始按钮，先全部恢复成未完成
    for (final TaskItem task in state.tasks) {
      if (task.isDone) {
        state.toggleTask(task.id);
      }
    }
    await goToTasks(tester);

    final List<TaskItem> tasks = state.tasks;
    final Finder firstStart = find.descendant(
      of: find.ancestor(
        of: find.text(tasks[0].title),
        matching: find.byType(TaskCard),
      ),
      matching: find.text('开始'),
    );
    await tester.tap(firstStart);
    await tester.pumpAndSettle();
    final String runningTaskId = timer.state.taskId!;

    // 换一张卡片再点开始：计时进行中应被拦住
    final Finder secondStart = find.descendant(
      of: find.ancestor(
        of: find.text(tasks[1].title),
        matching: find.byType(TaskCard),
      ),
      matching: find.text('开始'),
    );
    await tester.ensureVisible(secondStart);
    await tester.pumpAndSettle();
    await tester.tap(secondStart);
    await tester.pumpAndSettle();

    expect(timer.state.taskId, runningTaskId);
    expect(find.text('计时进行中，无法切换任务。'), findsOneWidget);
  });
}
