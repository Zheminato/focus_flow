import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:focus_flow/features/timer/domain/pomodoro_phase.dart';
import 'package:focus_flow/features/timer/domain/timer_session_result.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/app/state/app_scope.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/tasks/presentation/tasks_page.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/application/timer_scope.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/features/timer/domain/timer_status.dart';
import 'package:focus_flow/shared/models/task_timer_config.dart';
import 'package:focus_flow/shared/models/plan_focus_link.dart';

import '../support/fake_clock.dart';

void main() {
  testWidgets(
    'desktop: select then start; clock survives width changes and shares one timer',
    (tester) async {
      final state = AppState.demo();
      final timer = TimerController();
      final copy = CopyController();
      final id = state.addTask(
        title: 'MCP 预览计时测试',
        timerConfig: const TaskTimerConfig(
          mode: TimerMode.countdown,
          countdownMinutes: 42,
        ),
      )!;
      await tester.binding.setSurfaceSize(const Size(1080, 660));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: CopyScope(
            controller: copy,
            child: TimerScope(
              controller: timer,
              child: MaterialApp(
                theme: ThemeData(platform: TargetPlatform.windows),
                home: const Scaffold(body: TasksPage()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = find.byKey(ValueKey('desktop-timer-pick-' + id));
      final clock = find.byKey(const ValueKey('desktop-focus-clock'));
      final readout = find.byKey(const ValueKey('desktop-focus-clock-value'));
      final primary = find.byKey(const ValueKey('desktop-focus-primary'));
      expect(tester.getCenter(row).dx, lessThan(tester.getCenter(clock).dx));
      final wideClock = tester.getSize(clock).width;
      expect(find.text('专注显示'), findsOneWidget);
      expect(find.text('迷你窗'), findsOneWidget);
      expect(find.textContaining('长按'), findsNothing);
      final batch = find.text('多选');
      await tester.ensureVisible(batch);
      await tester.tap(batch);
      await tester.pumpAndSettle();
      expect(find.text('选择要管理的计时项'), findsOneWidget);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.textContaining('已选 1'), findsOneWidget);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(timer.status, TimerStatus.idle);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(timer.status, TimerStatus.idle);
      expect(tester.widget<Text>(readout).data, '42:00');
      await tester.tap(primary);
      await tester.pump(const Duration(milliseconds: 50));
      expect(timer.status, TimerStatus.running);
      expect(timer.state.taskId, id);
      final began = timer.state.startedAt;
      final hover = find.byKey(const ValueKey('desktop-focus-hover-opacity'));
      final end = find.byKey(const ValueKey('desktop-focus-adjusted-end'));
      expect(end, findsNothing);
      expect(tester.widget<AnimatedOpacity>(hover).opacity, 0);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(8, 8));
      await mouse.moveTo(tester.getCenter(clock));
      await tester.pump(const Duration(milliseconds: 160));
      expect(tester.widget<AnimatedOpacity>(hover).opacity, 1);
      final quickPlus = find.byKey(const ValueKey('desktop-focus-adjust-5'));
      await mouse.moveTo(tester.getCenter(quickPlus));
      await tester.pump(const Duration(milliseconds: 160));
      expect(tester.widget<AnimatedOpacity>(hover).opacity, 1);
      expect(
        end,
        findsOneWidget,
        reason: 'Hover alone shows the start and expected end.',
      );
      expect(find.byTooltip('增加 5 分钟'), findsNothing);
      expect(find.byTooltip('减少 5 分钟'), findsNothing);
      expect(find.byTooltip('调整本轮时长'), findsNothing);
      expect(
        find.byKey(const ValueKey('desktop-focus-adjust-menu')),
        findsNothing,
      );
      await mouse.down(tester.getCenter(quickPlus));
      await mouse.up();
      await tester.pump();
      expect(timer.state.targetSeconds, 47 * 60);
      expect(end, findsOneWidget);
      final firstEnd = tester.widget<Text>(end).data;

      final quickMinus = find.byKey(const ValueKey('desktop-focus-adjust--5'));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await mouse.moveTo(tester.getCenter(quickMinus));
      await mouse.down(tester.getCenter(quickMinus));
      await mouse.up();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(timer.state.targetSeconds, 46 * 60);
      expect(tester.widget<Text>(end).data, isNot(firstEnd));
      await mouse.moveTo(const Offset(8, 8));
      await tester.pump(const Duration(milliseconds: 160));
      expect(tester.widget<AnimatedOpacity>(hover).opacity, 0);
      expect(end, findsNothing);
      await mouse.moveTo(tester.getCenter(clock));
      await tester.pump(const Duration(milliseconds: 160));
      expect(
        end,
        findsOneWidget,
        reason: 'The time range returns on re-entering the clock.',
      );
      await mouse.removePointer();

      await tester.tapAt(
        tester.getCenter(clock),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 160));
      expect(tester.widget<AnimatedOpacity>(hover).opacity, 1);
      await tester.tapAt(
        tester.getCenter(clock),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 160));
      expect(tester.widget<AnimatedOpacity>(hover).opacity, 0);
      expect(timer.state.startedAt, began);
      expect(state.taskById(id)?.timerConfig.countdownMinutes, 42);

      // A one-minute adjustment can remain available after five minutes
      // no longer fits. A visibly enabled control must never be a no-op.
      for (var i = 0; i < 8; i++) {
        expect(timer.adjustActiveDuration(-5), isTrue);
      }
      for (var i = 0; i < 3; i++) {
        expect(timer.adjustActiveDuration(-1), isTrue);
      }
      await tester.pump();
      expect(timer.state.targetSeconds, 180);
      expect(tester.widget<IconButton>(quickMinus).onPressed, isNull);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(tester.widget<IconButton>(quickMinus).onPressed, isNotNull);
      tester.widget<IconButton>(quickMinus).onPressed!();
      expect(timer.state.targetSeconds, 120);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(tester.widget<IconButton>(quickMinus).onPressed, isNull);
      expect(state.taskById(id)?.timerConfig.countdownMinutes, 42);
      await tester.binding.setSurfaceSize(const Size(470, 580));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('选择计时项'), findsOneWidget);
      expect(tester.getSize(clock).width, lessThan(wideClock));
      expect(timer.state.startedAt, began);
      expect(timer.status, TimerStatus.running);
      await tester.ensureVisible(primary);
      await tester.tap(primary);
      await tester.pump(const Duration(milliseconds: 100));
      expect(timer.status, TimerStatus.paused);
      await tester.tap(primary);
      await tester.pump(const Duration(milliseconds: 100));
      expect(timer.status, TimerStatus.running);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      timer.dispose();
      state.dispose();
      copy.dispose();
    },
    skip: !Platform.isWindows,
  );

  testWidgets('a two-round desktop Pomodoro continues and counts work only', (
    tester,
  ) async {
    final state = AppState.demo();
    final clock = FakeClock();
    final timer = TimerController(clock: clock);
    final sessions = <TimerSessionResult>[];
    timer.onSessionFinished = sessions.add;
    final copy = CopyController();
    final id = state.addTask(
      title: 'Two-round workspace test',
      timerConfig: const TaskTimerConfig(
        mode: TimerMode.pomodoro,
        focusMinutes: 1,
        shortBreakMinutes: 1,
        targetFocusRounds: 2,
      ),
    )!;
    await tester.binding.setSurfaceSize(const Size(1080, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(timer.dispose);
    addTearDown(state.dispose);
    addTearDown(copy.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: CopyScope(
          controller: copy,
          child: TimerScope(
            controller: timer,
            child: MaterialApp(
              theme: ThemeData(platform: TargetPlatform.windows),
              home: const Scaffold(body: TasksPage()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.byKey(ValueKey('desktop-timer-pick-' + id));
    final primary = find.byKey(const ValueKey('desktop-focus-primary'));
    Future<void> pressPrimary() async {
      await tester.ensureVisible(primary);
      await tester.tap(primary);
      await tester.pump();
    }

    Future<void> finishMinute() async {
      clock.advance(const Duration(minutes: 1));
      timer.sync();
      await tester.pump();
    }

    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pump();
    await pressPrimary();
    expect(timer.state.taskId, id);
    await finishMinute();
    expect(timer.state.completedWorkRounds, 1);
    expect(sessions, hasLength(1));
    await pressPrimary();
    expect(timer.state.phase, PomodoroPhase.shortBreak);
    expect(find.textContaining('休息中'), findsOneWidget);
    expect(find.textContaining('番茄休息 · 专注中'), findsNothing);
    await finishMinute();
    expect(timer.state.phase.isBreak, isTrue);
    expect(sessions, hasLength(1), reason: '休息阶段不写专注记录');
    await pressPrimary();
    expect(
      timer.status,
      TimerStatus.running,
      reason: '开始下一轮 must start, not merely stage',
    );
    expect(timer.state.taskId, id);
    expect(timer.state.completedWorkRounds, 1);
    await finishMinute();
    expect(timer.state.completedWorkRounds, 2);
    expect(timer.isPomodoroCycleDone, isTrue);
    expect(sessions, hasLength(2));
    expect(find.textContaining('本组番茄已完成'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);

  testWidgets('free session never inherits a prior plan or timer preset', (
    tester,
  ) async {
    final state = AppState.demo();
    final clock = FakeClock();
    final timer = TimerController(clock: clock);
    final copy = CopyController();
    state.addTask(
      title: 'Existing preset',
      timerConfig: const TaskTimerConfig(
        mode: TimerMode.countdown,
        countdownMinutes: 42,
      ),
    );
    timer.startForPlan(
      const PlanFocusLink(
        planId: 'previous-plan',
        titleSnapshot: 'Previous plan',
      ),
      const TaskTimerConfig(mode: TimerMode.stopwatch),
    );
    clock.advance(const Duration(seconds: 65));
    timer.finish();
    expect(timer.state.planLink?.planId, 'previous-plan');
    await tester.binding.setSurfaceSize(const Size(1080, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(timer.dispose);
    addTearDown(state.dispose);
    addTearDown(copy.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: CopyScope(
          controller: copy,
          child: TimerScope(
            controller: timer,
            child: MaterialApp(
              theme: ThemeData(platform: TargetPlatform.windows),
              home: const Scaffold(body: TasksPage()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('desktop-timer-free-mode'));
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('自由正计时'));
    await tester.pumpAndSettle();
    final start = find.byKey(const ValueKey('desktop-focus-primary'));
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pump();
    expect(timer.status, TimerStatus.running);
    expect(timer.mode, TimerMode.stopwatch);
    expect(timer.state.taskId, isNull);
    expect(timer.state.planLink, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);
  testWidgets(
    'Finished linked Pomodoro offers plan continuation and a distinct fresh run',
    (tester) async {
      final clock = FakeClock();
      final timer = TimerController(clock: clock);
      final state = AppState.demo(now: clock.now());
      final copy = CopyController();
      final plan = state.createPlan(
        title: '继续同一计划测试',
        at: clock.now().add(const Duration(hours: 1)),
      )!;
      final link = PlanFocusLink(planId: plan.id, titleSnapshot: plan.title);
      const config = TaskTimerConfig(
        mode: TimerMode.pomodoro,
        focusMinutes: 1,
        targetFocusRounds: 1,
      );
      void advanceRound() => clock.advance(const Duration(seconds: 61));
      await tester.binding.setSurfaceSize(const Size(1080, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(timer.dispose);
      addTearDown(state.dispose);
      addTearDown(copy.dispose);
      timer.startForPlan(link, config);
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: CopyScope(
            controller: copy,
            child: TimerScope(
              controller: timer,
              child: MaterialApp(
                theme: ThemeData(platform: TargetPlatform.windows),
                home: const Scaffold(body: TasksPage()),
              ),
            ),
          ),
        ),
      );
      advanceRound();
      await tester.pump(const Duration(seconds: 1));
      expect(timer.isPomodoroCycleDone, isTrue);
      final continueAction = find.byKey(const ValueKey('plan-focus-continue'));
      expect(tester.widget<TextButton>(continueAction).onPressed, isNotNull);
      await tester.ensureVisible(continueAction);
      await tester.tap(continueAction);
      await tester.pump();
      expect(timer.status, TimerStatus.running);
      expect(timer.state.completedWorkRounds, 0);
      expect(timer.state.planLink, link);
      advanceRound();
      await tester.pump(const Duration(seconds: 1));
      final restart = find.byKey(const ValueKey('desktop-focus-primary'));
      await tester.ensureVisible(restart);
      await tester.tap(restart);
      await tester.pump();
      expect(timer.status, TimerStatus.running);
      expect(timer.state.planLink, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !Platform.isWindows,
  );
}
