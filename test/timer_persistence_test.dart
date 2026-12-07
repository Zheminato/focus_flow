import 'package:flutter_test/flutter_test.dart';

import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/data/timer_state_store.dart';
import 'package:focus_flow/features/timer/domain/pomodoro_phase.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/features/timer/domain/timer_state.dart';
import 'package:focus_flow/features/timer/domain/timer_status.dart';

import 'support/fake_clock.dart';

void main() {
  late FakeClock clock;
  late InMemoryTimerStateStore store;
  late TimerController controller;

  setUp(() {
    clock = FakeClock();
    store = InMemoryTimerStateStore();
    controller = TimerController(clock: clock, store: store);
  });

  tearDown(() => controller.dispose());

  /// 模拟「进程被杀后重新启动」：用同一份存储、同一个时钟新建控制器
  Future<TimerController> restart() async {
    final TimerController next = TimerController(clock: clock, store: store);
    await next.restore();
    addTearDown(next.dispose);
    return next;
  }

  group('运行状态保存', () {
    test('开始后写入起始时间戳，而不是每秒写一次', () async {
      controller.start();
      await controller.flush();

      final Map<String, Object?>? data = store.data;
      expect(data, isNotNull);
      expect(data!['mode'], 'stopwatch');
      expect(data['status'], 'running');
      expect(data['startedAt'], isA<int>());
    });

    test('暂停后累计秒数落盘，起点被清空', () async {
      controller.start();
      clock.advance(const Duration(seconds: 42));
      controller.pause();
      await controller.flush();

      final TimerState? saved = TimerState.fromJson(store.data!);
      expect(saved, isNotNull);
      expect(saved!.status, TimerStatus.paused);
      expect(saved.accumulatedSeconds, 42);
      expect(saved.startedAt, isNull);
    });
  });

  group('重启恢复', () {
    test('正计时按时间戳恢复，期间被杀死也算在内', () async {
      controller.start();
      clock.advance(const Duration(minutes: 3));
      await controller.flush();

      // 又过了 2 分钟才重新打开
      clock.advance(const Duration(minutes: 2));
      final TimerController restored = await restart();

      expect(restored.status, TimerStatus.running);
      expect(restored.displaySeconds, 300);
    });

    test('暂停状态重启后保持暂停', () async {
      controller.start();
      clock.advance(const Duration(seconds: 30));
      controller.pause();
      await controller.flush();

      clock.advance(const Duration(hours: 1));
      final TimerController restored = await restart();

      expect(restored.status, TimerStatus.paused);
      expect(restored.displaySeconds, 30);
    });

    test('倒计时在后台走完，重开后直接是完成状态', () async {
      controller.selectMode(TimerMode.countdown);
      controller.setCountdownMinutes(1);
      controller.start();
      await controller.flush();

      clock.advance(const Duration(minutes: 5));
      final TimerController restored = await restart();

      expect(restored.status, TimerStatus.finished);
      expect(restored.displaySeconds, 60);
      expect(restored.state.completionHandled, isTrue);
    });

    test('恢复的完成结果会补记一次，且只记一次', () async {
      controller.selectMode(TimerMode.countdown);
      controller.setCountdownMinutes(1);
      controller.start();
      await controller.flush();

      clock.advance(const Duration(minutes: 5));
      final List<int> recorded = <int>[];
      final TimerController restored = TimerController(
        clock: clock,
        store: store,
      );
      addTearDown(restored.dispose);
      await restored.restore();
      restored.onSessionFinished = (result) => recorded.add(result.seconds);
      restored.deliverPendingSession();
      restored.deliverPendingSession();

      expect(recorded, <int>[60]);
    });

    test('番茄钟恢复后阶段正确', () async {
      controller.selectMode(TimerMode.pomodoro);
      controller.start();
      clock.advance(const Duration(minutes: 25));
      controller.sync();
      controller.startBreak();
      clock.advance(const Duration(minutes: 2));
      await controller.flush();

      final TimerController restored = await restart();
      expect(restored.mode, TimerMode.pomodoro);
      expect(restored.state.phase, PomodoroPhase.shortBreak);
      expect(restored.status, TimerStatus.running);
      expect(restored.state.completedWorkRounds, 1);
      expect(restored.displaySeconds, 3 * 60);
    });

    test('完成休息后重开不能把休息补记成专注记录', () async {
      controller.selectMode(TimerMode.pomodoro);
      controller.start();
      clock.advance(const Duration(minutes: 25));
      controller.sync();
      controller.startBreak();
      clock.advance(const Duration(minutes: 5));
      controller.sync();
      await controller.flush();

      final restored = await restart();
      expect(restored.status, TimerStatus.finished);
      expect(restored.state.phase, PomodoroPhase.shortBreak);
      expect(restored.state.completedWorkRounds, 1);
      final seconds = <int>[];
      restored.onSessionFinished = (result) => seconds.add(result.seconds);
      restored.deliverPendingSession();
      expect(seconds, isEmpty);
    });

    test('重复恢复不会重复增加轮数', () async {
      controller.selectMode(TimerMode.pomodoro);
      controller.start();
      clock.advance(const Duration(minutes: 25));
      controller.sync();
      await controller.flush();

      final TimerController first = await restart();
      expect(first.state.completedWorkRounds, 1);

      // 再读一次同一份存储（等价于又一次冷启动）
      final TimerController second = await restart();
      expect(second.state.completedWorkRounds, 1);
    });

    test('恢复不会创建第二条计时：重复调用 restore 结果稳定', () async {
      controller.start();
      clock.advance(const Duration(seconds: 20));
      await controller.flush();

      final TimerController restored = await restart();
      final int first = restored.displaySeconds;
      await restored.restore();
      expect(restored.displaySeconds, first);
    });
  });

  group('脏数据保护', () {
    test('模式字段非法时安全回到空闲', () async {
      store.data = <String, Object?>{'mode': 'not-a-mode'};

      final TimerController restored = await restart();
      expect(restored.status, TimerStatus.idle);
      expect(restored.restoreFailed, isTrue);
      expect(store.data, isNull, reason: '坏数据应被清掉');
    });

    test('运行中缺少起始时间戳视为不可恢复', () async {
      store.data = <String, Object?>{
        'mode': 'countdown',
        'status': 'running',
        'phase': 'work',
        'target': 1500,
        'accumulated': 0,
        'rounds': 0,
      };

      final TimerController restored = await restart();
      expect(restored.status, TimerStatus.idle);
      expect(restored.restoreFailed, isTrue);
    });

    test('目标时长超出上限视为不可恢复', () async {
      store.data = <String, Object?>{
        'mode': 'countdown',
        'status': 'idle',
        'phase': 'work',
        'target': 999999,
        'accumulated': 0,
        'rounds': 0,
      };

      final TimerController restored = await restart();
      expect(restored.status, TimerStatus.idle);
      expect(restored.restoreFailed, isTrue);
    });

    test('字段类型错误视为不可恢复', () async {
      store.data = <String, Object?>{
        'mode': 'countdown',
        'status': 'paused',
        'phase': 'work',
        'target': '1500',
        'accumulated': 0,
        'rounds': 0,
      };

      final TimerController restored = await restart();
      expect(restored.status, TimerStatus.idle);
      expect(restored.restoreFailed, isTrue);
    });

    test('存储为空时保持默认状态', () async {
      final TimerController restored = await restart();
      expect(restored.status, TimerStatus.idle);
      expect(restored.mode, TimerMode.stopwatch);
      expect(restored.restoreFailed, isFalse);
    });
  });
}
