import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/task_timer_config.dart';

void main() {
  group('默认值与取值', () {
    test('默认是正计时，其它参数用产品默认值', () {
      const TaskTimerConfig config = TaskTimerConfig();
      expect(config.mode, TimerMode.stopwatch);
      expect(config.countdownMinutes, 25);
      expect(config.focusMinutes, 25);
      expect(config.shortBreakMinutes, 5);
      expect(config.longBreakMinutes, 15);
      expect(config.longBreakInterval, 4);
      expect(config.targetFocusRounds, 1);
      expect(config.isDefault, isTrue);
    });

    test('倒计时秒数由分钟换算', () {
      expect(const TaskTimerConfig(countdownMinutes: 45).countdownSeconds, 2700);
    });

    test('改过任意字段就不再是默认配置', () {
      expect(const TaskTimerConfig(countdownMinutes: 45).isDefault, isFalse);
      expect(const TaskTimerConfig(mode: TimerMode.pomodoro).isDefault, isFalse);
    });
  });

  group('copyWith 与相等性', () {
    test('只改指定字段', () {
      const TaskTimerConfig base = TaskTimerConfig(
        mode: TimerMode.pomodoro,
        focusMinutes: 45,
        targetFocusRounds: 3,
      );
      final TaskTimerConfig next = base.copyWith(shortBreakMinutes: 10);
      expect(next.mode, TimerMode.pomodoro);
      expect(next.focusMinutes, 45);
      expect(next.targetFocusRounds, 3);
      expect(next.shortBreakMinutes, 10);
    });

    test('同值即相等，哈希一致', () {
      const TaskTimerConfig a = TaskTimerConfig(mode: TimerMode.countdown, countdownMinutes: 30);
      const TaskTimerConfig b = TaskTimerConfig(mode: TimerMode.countdown, countdownMinutes: 30);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });
  });

  group('序列化', () {
    test('往返后完全一致', () {
      const TaskTimerConfig config = TaskTimerConfig(
        mode: TimerMode.pomodoro,
        focusMinutes: 45,
        shortBreakMinutes: 8,
        longBreakMinutes: 20,
        longBreakInterval: 3,
        targetFocusRounds: 4,
      );
      expect(TaskTimerConfig.fromJson(config.toJson()), config);
    });

    test('老版本数据没有配置字段时回落到正计时', () {
      expect(TaskTimerConfig.fromJson(null), const TaskTimerConfig());
      expect(TaskTimerConfig.fromJson(<String, Object?>{}), const TaskTimerConfig());
      expect(TaskTimerConfig.fromJson('坏了'), const TaskTimerConfig());
    });

    test('缺哪个字段就补哪个字段的默认值', () {
      final TaskTimerConfig config = TaskTimerConfig.fromJson(<String, Object?>{
        'mode': 'pomodoro',
        'focusMinutes': 50,
      });
      expect(config.mode, TimerMode.pomodoro);
      expect(config.focusMinutes, 50);
      expect(config.shortBreakMinutes, 5);
      expect(config.targetFocusRounds, 1);
    });

    test('越界值夹回合法区间而不是丢弃整条', () {
      final TaskTimerConfig config = TaskTimerConfig.fromJson(<String, Object?>{
        'mode': 'countdown',
        'countdownMinutes': 5000,
        'shortBreakMinutes': 0,
        'targetFocusRounds': 999,
      });
      expect(config.countdownMinutes, TaskTimerConfig.maxMinutes);
      expect(config.shortBreakMinutes, 1);
      expect(config.targetFocusRounds, TaskTimerConfig.maxTargetFocusRounds);
    });

    test('非法模式名回落到正计时', () {
      final TaskTimerConfig config =
          TaskTimerConfig.fromJson(<String, Object?>{'mode': 'teleport'});
      expect(config.mode, TimerMode.stopwatch);
    });

    test('字符串数字也能读（避免历史脏数据）', () {
      final TaskTimerConfig config =
          TaskTimerConfig.fromJson(<String, Object?>{'countdownMinutes': '45'});
      expect(config.countdownMinutes, 45);
    });

    test('copyWith 传入越界值会被夹回范围', () {
      final TaskTimerConfig config =
          const TaskTimerConfig().copyWith(countdownMinutes: 3000, shortBreakMinutes: 0);
      expect(config.countdownMinutes, TaskTimerConfig.maxMinutes);
      expect(config.shortBreakMinutes, 1);
    });

    test('normalized 对合法配置是恒等变换', () {
      const TaskTimerConfig config =
          TaskTimerConfig(mode: TimerMode.pomodoro, focusMinutes: 45);
      expect(config.normalized(), config);
    });
  });
}
