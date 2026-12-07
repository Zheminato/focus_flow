import 'package:flutter_test/flutter_test.dart';

import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/domain/pomodoro_phase.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/features/timer/domain/timer_session_result.dart';
import 'package:focus_flow/features/timer/domain/timer_status.dart';

import 'support/fake_clock.dart';

/// 记录回调次数，用来验证「完成只触发一次」
List<TimerSessionResult> _collect(TimerController controller) {
  final List<TimerSessionResult> results = <TimerSessionResult>[];
  controller.onSessionFinished = results.add;
  return results;
}

void main() {
  late FakeClock clock;
  late TimerController controller;

  setUp(() {
    clock = FakeClock();
    controller = TimerController(clock: clock);
  });

  tearDown(() => controller.dispose());

  // ---------------------------------------------------------------------------
  group('正计时', () {
    test('初始为 0，开始后按真实时间增加', () {
      expect(controller.mode, TimerMode.stopwatch);
      expect(controller.status, TimerStatus.idle);
      expect(controller.displaySeconds, 0);

      controller.start();
      clock.advance(const Duration(seconds: 65));
      expect(controller.displaySeconds, 65);
    });

    test('暂停后时间凝固，继续后接着算而不是从零开始', () {
      controller.start();
      clock.advance(const Duration(seconds: 30));
      controller.pause();
      expect(controller.status, TimerStatus.paused);

      clock.advance(const Duration(minutes: 10));
      expect(controller.displaySeconds, 30, reason: '暂停期间不应继续累加');

      controller.resume();
      clock.advance(const Duration(seconds: 15));
      expect(controller.displaySeconds, 45, reason: '继续后应从 30 秒接着算');
    });

    test('结束后进入完成状态，结果等于实际时长', () {
      controller.start();
      clock.advance(const Duration(minutes: 5));
      controller.finish();

      expect(controller.status, TimerStatus.finished);
      expect(controller.displaySeconds, 300);
      expect(controller.state.resultSeconds, 300);
    });

    test('重置后归零，且不影响模式与关联任务', () {
      controller.attachTask('t01', '写周报');
      controller.start();
      clock.advance(const Duration(seconds: 40));
      controller.reset();

      expect(controller.status, TimerStatus.idle);
      expect(controller.displaySeconds, 0);
      expect(controller.mode, TimerMode.stopwatch);
      expect(controller.state.taskId, 't01');
    });

    test('连续点击开始不会叠加时间', () {
      controller.start();
      clock.advance(const Duration(seconds: 10));
      controller.start();
      controller.start();
      clock.advance(const Duration(seconds: 10));

      expect(controller.displaySeconds, 20, reason: '重复开始不应新建一条计时');
    });

    test('连续点击暂停不会把时间算两遍', () {
      controller.start();
      clock.advance(const Duration(seconds: 10));
      controller.pause();
      controller.pause();
      controller.pause();

      expect(controller.displaySeconds, 10);
      controller.resume();
      clock.advance(const Duration(seconds: 5));
      expect(controller.displaySeconds, 15);
    });

    test('未开始时点结束什么都不做', () {
      controller.finish();
      expect(controller.status, TimerStatus.idle);
      expect(controller.displaySeconds, 0);
    });
  });

  // ---------------------------------------------------------------------------
  group('倒计时', () {
    setUp(() {
      controller.selectMode(TimerMode.countdown);
    });

    test('默认 25 分钟，开始后递减', () {
      expect(controller.state.targetSeconds, 25 * 60);
      expect(controller.displaySeconds, 25 * 60);

      controller.start();
      clock.advance(const Duration(seconds: 90));
      expect(controller.displaySeconds, 25 * 60 - 90);
    });

    test('暂停后剩余时间不变，继续后准确接着走', () {
      controller.setCountdownMinutes(1);
      controller.start();
      clock.advance(const Duration(seconds: 20));
      controller.pause();

      clock.advance(const Duration(minutes: 5));
      expect(controller.displaySeconds, 40);

      controller.resume();
      clock.advance(const Duration(seconds: 10));
      expect(controller.displaySeconds, 30);
    });

    test('归零后进入完成状态，不超过目标时长', () {
      controller.setCountdownMinutes(1);
      final List<TimerSessionResult> results = _collect(controller);

      controller.start();
      clock.advance(const Duration(minutes: 3));
      controller.sync();

      expect(controller.status, TimerStatus.finished);
      expect(controller.displaySeconds, 60, reason: '结束后显示本次时长');
      expect(controller.state.elapsedSeconds(clock.now()), 60);
      expect(results, hasLength(1));
      expect(results.single.seconds, 60);
    });

    test('完成事件只触发一次', () {
      controller.setCountdownMinutes(1);
      final List<TimerSessionResult> results = _collect(controller);

      controller.start();
      clock.advance(const Duration(minutes: 2));
      controller.sync();
      controller.sync();
      clock.advance(const Duration(minutes: 2));
      controller.sync();

      expect(results, hasLength(1), reason: '重复校正不能重复记账');
    });

    test('完成后继续推进时间也不会出现负数', () {
      controller.setCountdownMinutes(1);
      controller.start();
      clock.advance(const Duration(hours: 2));
      controller.sync();

      expect(controller.displaySeconds, greaterThanOrEqualTo(0));
      expect(controller.displaySeconds, 60, reason: '结束后显示本次时长，而不是 -60');
      expect(controller.status, TimerStatus.finished);
    });

    test('结束早于归零时记录实际已专注的时间', () {
      controller.setCountdownMinutes(25);
      controller.start();
      clock.advance(const Duration(minutes: 10));
      controller.finish();

      expect(controller.status, TimerStatus.finished);
      expect(controller.state.resultSeconds, 600);
    });

    test('自定义时长拒绝非法输入', () {
      final int before = controller.state.targetSeconds;

      expect(controller.setCountdownMinutes(0), isFalse);
      expect(controller.setCountdownMinutes(-5), isFalse);
      expect(controller.setCountdownMinutes(1441), isFalse);
      expect(controller.state.targetSeconds, before);

      expect(controller.setCountdownMinutes(1), isTrue);
      expect(controller.setCountdownMinutes(1440), isTrue);
      expect(controller.state.targetSeconds, 1440 * 60);
    });

    test('重新设置时长后回到未开始状态', () {
      controller.start();
      clock.advance(const Duration(seconds: 30));
      controller.pause();

      // 进行中不允许改时长
      expect(controller.setCountdownMinutes(45), isFalse);
      expect(controller.state.targetSeconds, 25 * 60);

      controller.reset();
      expect(controller.setCountdownMinutes(45), isTrue);
      expect(controller.status, TimerStatus.idle);
      expect(controller.displaySeconds, 45 * 60);
    });
  });

  // ---------------------------------------------------------------------------
  group('番茄钟', () {
    setUp(() {
      controller.selectMode(TimerMode.pomodoro);
    });

    /// 跑完一整段工作
    void completeWork() {
      controller.start();
      clock.advance(const Duration(minutes: 25));
      controller.sync();
    }

    test('默认 25 分钟工作阶段', () {
      expect(controller.state.phase, PomodoroPhase.work);
      expect(controller.state.targetSeconds, 25 * 60);
    });

    test('第 1 轮结束后进入短休息，休息不增加轮数', () {
      completeWork();
      expect(controller.status, TimerStatus.finished);
      expect(controller.state.completedWorkRounds, 1);
      expect(controller.nextBreakPhase, PomodoroPhase.shortBreak);

      controller.startBreak();
      expect(controller.state.phase, PomodoroPhase.shortBreak);
      expect(controller.status, TimerStatus.running);
      expect(controller.state.targetSeconds, 5 * 60);

      clock.advance(const Duration(minutes: 5));
      controller.sync();
      expect(controller.status, TimerStatus.finished);
      expect(controller.state.completedWorkRounds, 1, reason: '休息不增加工作轮数');
    });

    test('第 2、3 轮仍是短休息', () {
      for (int round = 1; round <= 3; round++) {
        completeWork();
        expect(controller.state.completedWorkRounds, round);
        expect(
          controller.nextBreakPhase,
          PomodoroPhase.shortBreak,
          reason: '第 $round 轮应进入短休息',
        );
        controller.startBreak();
        clock.advance(const Duration(minutes: 5));
        controller.sync();
        controller.startNextRound();
      }
    });

    test('第 4 轮结束后进入长休息', () {
      for (int round = 1; round <= 4; round++) {
        completeWork();
        expect(controller.state.completedWorkRounds, round);
        controller.startBreak();
        expect(
          controller.state.phase,
          round == 4 ? PomodoroPhase.longBreak : PomodoroPhase.shortBreak,
        );
        expect(
          controller.state.targetSeconds,
          round == 4 ? 15 * 60 : 5 * 60,
        );
        clock.advance(
          Duration(minutes: round == 4 ? 15 : 5),
        );
        controller.sync();
        controller.startNextRound();
      }
    });

    test('长休息结束后可以开始下一轮工作', () {
      for (int round = 1; round <= 4; round++) {
        completeWork();
        controller.startBreak();
        clock.advance(
          Duration(minutes: round == 4 ? 15 : 5),
        );
        controller.sync();
        controller.startNextRound();
      }

      expect(controller.state.phase, PomodoroPhase.work);
      expect(controller.status, TimerStatus.idle);
      expect(controller.displaySeconds, 25 * 60);
      expect(controller.state.completedWorkRounds, 4);

      // 第 5 轮完成后回到短休息
      completeWork();
      expect(controller.state.completedWorkRounds, 5);
      expect(controller.nextBreakPhase, PomodoroPhase.shortBreak);
    });

    test('中途放弃不增加轮数', () {
      controller.start();
      clock.advance(const Duration(minutes: 10));
      controller.reset();

      expect(controller.status, TimerStatus.idle);
      expect(controller.state.completedWorkRounds, 0);
      expect(controller.state.phase, PomodoroPhase.work);
    });

    test('暂停后阶段与轮数保持不变', () {
      controller.start();
      clock.advance(const Duration(minutes: 10));
      controller.pause();

      expect(controller.state.phase, PomodoroPhase.work);
      expect(controller.state.completedWorkRounds, 0);
      expect(controller.displaySeconds, 15 * 60);

      controller.resume();
      clock.advance(const Duration(minutes: 15));
      controller.sync();
      expect(controller.state.completedWorkRounds, 1);
    });

    test('阶段转换只发生一次', () {
      final List<TimerSessionResult> results = _collect(controller);

      completeWork();
      controller.sync();
      controller.sync();
      expect(controller.state.completedWorkRounds, 1);
      expect(results, hasLength(1));
    });

    test('重置整个循环会把轮数清零', () {
      completeWork();
      controller.startBreak();
      controller.resetPomodoroCycle();

      expect(controller.state.completedWorkRounds, 0);
      expect(controller.state.phase, PomodoroPhase.work);
      expect(controller.status, TimerStatus.idle);
    });

    test('休息阶段重置回到工作阶段', () {
      completeWork();
      controller.startBreak();
      controller.reset();

      expect(controller.state.phase, PomodoroPhase.work);
      expect(controller.state.completedWorkRounds, 1, reason: '已完成轮数应保留');
      expect(controller.displaySeconds, 25 * 60);
    });

    test('工作完成状态下不能直接再开始（必须走休息或重置）', () {
      completeWork();
      controller.start();
      expect(controller.status, TimerStatus.finished);
    });
  });

  // ---------------------------------------------------------------------------
  group('模式切换与边界', () {
    test('计时进行中不允许切换模式', () {
      controller.start();
      expect(controller.selectMode(TimerMode.countdown), isFalse);
      expect(controller.mode, TimerMode.stopwatch);

      controller.pause();
      expect(controller.selectMode(TimerMode.countdown), isFalse);

      controller.reset();
      expect(controller.selectMode(TimerMode.countdown), isTrue);
      expect(controller.mode, TimerMode.countdown);
      expect(controller.status, TimerStatus.idle);
    });

    test('切换模式会清掉上一段的进度，但保留关联任务', () {
      controller.attachTask('t02', '读论文');
      controller.start();
      clock.advance(const Duration(seconds: 30));
      controller.reset();
      controller.selectMode(TimerMode.pomodoro);

      expect(controller.state.taskId, 't02');
      expect(controller.displaySeconds, 25 * 60);
    });

    test('计时进行中不能更换关联任务', () {
      expect(controller.attachTask('t01', '写周报'), isTrue);
      controller.start();
      expect(controller.attachTask('t02', '别的'), isFalse);
      expect(controller.state.taskId, 't01');
    });

    test('关联任务被删除时解除关联，计时继续', () {
      controller.attachTask('t01', '写周报');
      controller.start();
      clock.advance(const Duration(seconds: 10));

      controller.onTaskDeleted('t01');
      expect(controller.state.taskId, isNull);
      expect(controller.status, TimerStatus.running);
      expect(controller.displaySeconds, 10);
    });

    test('系统时间被往回改时计时不倒退', () {
      controller.start();
      clock.advance(const Duration(seconds: 60));
      expect(controller.displaySeconds, 60);

      clock.jumpTo(clock.now().subtract(const Duration(hours: 1)));
      expect(controller.displaySeconds, lessThanOrEqualTo(60));
      expect(controller.displaySeconds, greaterThanOrEqualTo(0));
    });

    test('暂停中重置回到初始值', () {
      controller.start();
      clock.advance(const Duration(seconds: 30));
      controller.pause();
      controller.reset();

      expect(controller.status, TimerStatus.idle);
      expect(controller.displaySeconds, 0);
    });

    test('不足 1 分钟结束仍保留结果时长，但不产生统计记录', () {
      controller.selectMode(TimerMode.countdown);
      controller.setCountdownMinutes(1);
      final List<TimerSessionResult> results = _collect(controller);
      controller.start();
      clock.advance(const Duration(seconds: 30));
      controller.finish();

      expect(controller.status, TimerStatus.finished);
      expect(controller.state.resultSeconds, 30);
      expect(results, isEmpty, reason: '30 秒不构成一次可统计的专注');
    });
  });
}
