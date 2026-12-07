import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/data/sqlite_timer_state_store.dart';
import 'package:focus_flow/features/timer/domain/pomodoro_phase.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/features/timer/domain/timer_session_result.dart';
import 'package:focus_flow/features/timer/domain/timer_status.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:focus_flow/shared/models/task_timer_config.dart';

import '../support/fake_clock.dart';

void main() {
  test(
    'active countdown changes only runtime duration and restores its preset',
    () async {
      final scratch = await Directory.systemTemp.createTemp(
        'focusflow-adjust-countdown-',
      );
      addTearDown(() => scratch.delete(recursive: true));
      final database = await FocusFlowDatabase.open(
        path: scratch.uri.resolve('test.db').toFilePath(),
      );
      addTearDown(database.close);
      final store = SqliteTimerStateStore(database);
      final clock = FakeClock();
      final controller = TimerController(clock: clock, store: store);
      addTearDown(controller.dispose);

      expect(controller.adjustActiveDuration(1), false);
      controller.start();
      expect(controller.canAdjustActiveDuration(1), false);
      expect(controller.adjustActiveDuration(1), false);
      controller.reset();
      controller.selectMode(TimerMode.countdown);
      expect(controller.setCountdownMinutes(10), true);
      controller.start();
      clock.advance(const Duration(seconds: 90));
      final anchor = controller.state.startedAt;
      final sessionStart = controller.state.sessionStartedAt;
      expect(controller.canAdjustActiveDuration(5), true);
      expect(controller.adjustActiveDuration(5), true);
      expect(controller.state.targetSeconds, 900);
      expect(controller.displaySeconds, 810);
      expect(controller.state.startedAt, anchor);
      expect(controller.state.sessionStartedAt, sessionStart);
      expect(controller.countdownMinutes, 10);
      expect(controller.adjustActiveDuration(2), false);
      expect(controller.adjustActiveDuration(-5), true);
      expect(controller.state.targetSeconds, 600);
      controller.pause();
      expect(controller.adjustActiveDuration(-1), true);
      expect(controller.state.accumulatedSeconds, 90);
      expect(controller.state.startedAt, isNull);
      await controller.flush();
      final persisted = await store.read();
      expect(persisted?['target'], 540);
      expect(persisted?['presetCountdownMinutes'], 10);

      clock.advance(const Duration(hours: 1));
      final resumed = TimerController(clock: clock, store: store);
      addTearDown(resumed.dispose);
      await resumed.restore();
      expect(resumed.status, TimerStatus.paused);
      expect(resumed.displaySeconds, 450);
      expect(resumed.countdownMinutes, 10);
      expect(resumed.state.sessionStartedAt, sessionStart);
      resumed.resume();
      clock.advance(const Duration(seconds: 30));
      expect(resumed.displaySeconds, 420);
      resumed.reset();
      resumed.start();
      expect(resumed.state.targetSeconds, 600);
      await resumed.flush();
    },
    skip: !Platform.isWindows,
  );

  test('running and paused Pomodoro phase adjustments survive restart; next phases use original presets', () async {
    final scratch = await Directory.systemTemp.createTemp(
      'focusflow-adjust-pomodoro-',
    );
    addTearDown(() => scratch.delete(recursive: true));
    final database = await FocusFlowDatabase.open(
      path: scratch.uri.resolve('test.db').toFilePath(),
    );
    addTearDown(database.close);
    final store = SqliteTimerStateStore(database);
    final clock = FakeClock();
    final records = <TimerSessionResult>[];
    TimerController make() {
      final controller = TimerController(
        clock: clock,
        store: store,
        onSessionFinished: records.add,
      );
      addTearDown(controller.dispose);
      return controller;
    }

    const config = TaskTimerConfig(
      mode: TimerMode.pomodoro,
      focusMinutes: 4,
      shortBreakMinutes: 2,
      longBreakMinutes: 3,
      longBreakInterval: 2,
      targetFocusRounds: 3,
    );
    final task = TaskItem(
      id: 'synthetic',
      title: 'Sample work',
      createdAt: clock.now(),
      timerConfig: config,
    );
    final active = make();
    expect(active.startForTask(task, config), true);
    expect(active.adjustActiveDuration(1), true);
    clock.advance(const Duration(minutes: 2));
    await active.flush();
    final restarted = make();
    await restarted.restore();
    expect(restarted.status, TimerStatus.running);
    expect(restarted.displaySeconds, 180);
    expect(restarted.config, config);
    expect(restarted.state.taskId, task.id);
    clock.advance(const Duration(minutes: 3));
    restarted.sync();
    expect(restarted.status, TimerStatus.finished);
    expect(records.single.seconds, 300);
    expect(records.single.targetSeconds, 300);
    expect(records.single.taskId, task.id);
    expect(records.single.startedAt, task.createdAt);
    restarted.startBreak();
    expect(restarted.state.phase, PomodoroPhase.shortBreak);
    expect(restarted.state.targetSeconds, 120);
    expect(restarted.adjustActiveDuration(-1), true);
    clock.advance(const Duration(seconds: 20));
    restarted.pause();
    expect(restarted.adjustActiveDuration(5), true);
    expect(restarted.state.targetSeconds, 360);
    await restarted.flush();

    final afterBreakPause = make();
    await afterBreakPause.restore();
    expect(afterBreakPause.status, TimerStatus.paused);
    expect(afterBreakPause.displaySeconds, 340);
    expect(afterBreakPause.config, config);
    afterBreakPause.resume();
    clock.advance(const Duration(seconds: 340));
    afterBreakPause.sync();
    expect(afterBreakPause.status, TimerStatus.finished);
    expect(records, hasLength(1));
    afterBreakPause.startNextRound();
    expect(afterBreakPause.state.targetSeconds, 240);
    afterBreakPause.start();
    clock.advance(const Duration(minutes: 4));
    afterBreakPause.sync();
    expect(records, hasLength(2));
    expect(afterBreakPause.isPomodoroCycleDone, false);
    afterBreakPause.startBreak();
    expect(afterBreakPause.state.phase, PomodoroPhase.longBreak);
    expect(afterBreakPause.state.targetSeconds, 180);
    expect(afterBreakPause.adjustActiveDuration(1), true);
    expect(afterBreakPause.state.targetSeconds, 240);
    await afterBreakPause.flush();
  }, skip: !Platform.isWindows);

  test('duration cannot cross zero remaining, exceed storage limit, or revive elapsed run', () {
    final clock = FakeClock();
    final timer = TimerController(clock: clock);
    addTearDown(timer.dispose);
    timer.selectMode(TimerMode.countdown);
    timer.setCountdownMinutes(2);
    timer.start();
    clock.advance(const Duration(seconds: 60));
    final state = timer.state;
    expect(timer.canAdjustActiveDuration(-1), false);
    expect(timer.adjustActiveDuration(-1), false);
    expect(timer.state, same(state));
    clock.advance(const Duration(seconds: 60));
    expect(timer.adjustActiveDuration(5), false);
    timer.sync();
    expect(timer.adjustActiveDuration(1), false);
    timer.reset();
    timer.setCountdownMinutes(24 * 60);
    timer.start();
    expect(timer.adjustActiveDuration(1), false);
    expect(timer.adjustActiveDuration(5), false);
    expect(timer.adjustActiveDuration(-5), true);
    expect(timer.state.targetSeconds, (24 * 60 - 5) * 60);
  });
}
