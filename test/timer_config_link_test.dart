import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/domain/pomodoro_phase.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/features/timer/domain/timer_status.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:focus_flow/shared/models/task_timer_config.dart';

import 'support/fake_clock.dart';

TaskItem _task({
  String id = 'task_1',
  String title = '高数',
  TaskTimerConfig config = const TaskTimerConfig(),
}) {
  return TaskItem(
    id: id,
    title: title,
    createdAt: DateTime(2026, 12, 1, 9),
    quadrant: Quadrant.importantNotUrgent,
    timerConfig: config,
  );
}

void main() {
  late FakeClock clock;
  late TimerController controller;

  setUp(() {
    clock = FakeClock();
    controller = TimerController(clock: clock);
  });

  tearDown(() => controller.dispose());

  group('从待办启动', () {
    test('倒计时按待办保存的时长开始', () {
      final TaskItem task = _task(
        config: const TaskTimerConfig(mode: TimerMode.countdown, countdownMinutes: 45),
      );
      expect(controller.startForTask(task, task.timerConfig), isTrue);

      expect(controller.state.mode, TimerMode.countdown);
      expect(controller.state.status, TimerStatus.running);
      expect(controller.state.targetSeconds, 45 * 60);
      expect(controller.state.taskId, task.id);
      expect(controller.state.taskTitle, task.title);
    });

    test('正计时不设目标时长', () {
      final TaskItem task = _task();
      controller.startForTask(task, task.timerConfig);
      expect(controller.state.targetSeconds, 0);
      clock.advance(const Duration(minutes: 3));
      expect(controller.state.elapsedSeconds(clock.now()), 180);
    });

    test('番茄钟用待办自己的专注时长', () {
      final TaskItem task = _task(
        config: const TaskTimerConfig(
          mode: TimerMode.pomodoro,
          focusMinutes: 1,
          shortBreakMinutes: 1,
        ),
      );
      controller.startForTask(task, task.timerConfig);
      expect(controller.state.mode, TimerMode.pomodoro);
      expect(controller.state.phase, PomodoroPhase.work);
      expect(controller.state.targetSeconds, 60);

      clock.advance(const Duration(seconds: 60));
      controller.sync();

      expect(controller.state.status, TimerStatus.finished);
      expect(controller.state.completedWorkRounds, 1);
      expect(controller.nextBreakPhase, PomodoroPhase.shortBreak);
    });

    test('计时进行中不能再启动另一条待办', () {
      controller.startForTask(_task(), const TaskTimerConfig());
      final bool started = controller.startForTask(
        _task(id: 'task_2'),
        const TaskTimerConfig(mode: TimerMode.countdown),
      );
      expect(started, isFalse);
      expect(controller.state.taskId, 'task_1');
    });

    test('配置快照不受之后修改待办的影响', () {
      const TaskTimerConfig original =
          TaskTimerConfig(mode: TimerMode.countdown, countdownMinutes: 30);
      final TaskItem task = _task(config: original);
      controller.startForTask(task, original);

      // 模拟用户在执行中把待办改成 90 分钟的另一个模式
      final TaskTimerConfig changed =
          original.copyWith(mode: TimerMode.pomodoro, countdownMinutes: 90);
      expect(task.copyWith(timerConfig: changed).timerConfig, isNot(original));

      // 正在跑的这一次仍是 30 分钟倒计时
      expect(controller.state.mode, TimerMode.countdown);
      expect(controller.state.targetSeconds, 30 * 60);
      expect(controller.config, original);
    });

    test('从倒计时切到番茄钟时目标时长跟着换', () {
      controller.startForTask(
        _task(),
        const TaskTimerConfig(mode: TimerMode.countdown, countdownMinutes: 10),
      );
      controller.finish();
      controller.reset();

      controller.startForTask(
        _task(id: 'task_2'),
        const TaskTimerConfig(mode: TimerMode.pomodoro, focusMinutes: 15),
      );
      expect(controller.state.mode, TimerMode.pomodoro);
      expect(controller.state.targetSeconds, 15 * 60);
    });
  });

  group('番茄钟目标轮数', () {
    test('做满设定的轮数后判定流程结束，不再安排休息', () {
      final TaskTimerConfig config = const TaskTimerConfig(
        mode: TimerMode.pomodoro,
        focusMinutes: 1,
        shortBreakMinutes: 1,
        targetFocusRounds: 1,
      );
      controller.startForTask(_task(), config);

      clock.advance(const Duration(minutes: 1));
      controller.sync();

      expect(controller.state.status, TimerStatus.finished);
      expect(controller.isPomodoroCycleDone, isTrue);

      // 已做满轮数：点击「开始休息」不应生效
      controller.startBreak();
      expect(controller.state.phase, PomodoroPhase.work);
      expect(controller.state.status, TimerStatus.finished);
    });

    test('两轮任务：第一轮后正常进休息，第二轮后才结束', () {
      final TaskTimerConfig config = const TaskTimerConfig(
        mode: TimerMode.pomodoro,
        focusMinutes: 1,
        shortBreakMinutes: 1,
        longBreakMinutes: 2,
        longBreakInterval: 2,
        targetFocusRounds: 2,
      );
      controller.startForTask(_task(), config);

      clock.advance(const Duration(minutes: 1));
      controller.sync();
      expect(controller.isPomodoroCycleDone, isFalse);

      controller.startBreak();
      expect(controller.state.phase, PomodoroPhase.shortBreak);
      clock.advance(const Duration(minutes: 1));
      controller.sync();
      expect(controller.state.status, TimerStatus.finished);

      controller.startNextRound();
      expect(controller.state.phase, PomodoroPhase.work);
      expect(controller.state.status, TimerStatus.idle);

      controller.start();
      clock.advance(const Duration(minutes: 1));
      controller.sync();

      expect(controller.state.completedWorkRounds, 2);
      expect(controller.isPomodoroCycleDone, isTrue);
      // 第 2 轮之后本该是长休息，但因为已做满轮数，流程直接结束
      expect(controller.nextBreakPhase, PomodoroPhase.longBreak);
    });

    test('首页手动切番茄钟时不限轮数，保持一直循环', () {
      controller.selectMode(TimerMode.pomodoro);
      controller.start();
      clock.advance(const Duration(minutes: 25));
      controller.sync();

      expect(controller.state.completedWorkRounds, 1);
      expect(controller.isPomodoroCycleDone, isFalse);
      controller.startBreak();
      expect(controller.state.phase, PomodoroPhase.shortBreak);
    });
  });
}
