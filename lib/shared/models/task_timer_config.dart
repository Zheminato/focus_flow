import 'package:material_ui/material_ui.dart';

import '../../features/timer/domain/timer_mode.dart';

/// 一条待办自己的计时配置。
///
/// 设计要点：
/// - 配置跟着待办走，而不是跟着计时器走：同一时间只有一个计时器，
///   但每条待办可以有自己的模式和时长；
/// - 所有字段都带默认值，老版本数据缺字段时直接按默认值补，不需要迁移脚本；
/// - 计时开始时由 [TimerController] 复制一份快照，运行中改这里不会影响正在跑的计时。
///
/// 依赖说明：这里只引用了 [TimerMode] 这一个枚举，
/// 具体的阶段换算（工作/短休息/长休息）留给计时内核，避免模型层反向依赖计时规则。
@immutable
class TaskTimerConfig {
  const TaskTimerConfig({
    this.mode = TimerMode.stopwatch,
    this.countdownMinutes = defaultCountdownMinutes,
    this.focusMinutes = defaultFocusMinutes,
    this.shortBreakMinutes = defaultShortBreakMinutes,
    this.longBreakMinutes = defaultLongBreakMinutes,
    this.longBreakInterval = defaultLongBreakInterval,
    this.targetFocusRounds = defaultTargetFocusRounds,
  }) : assert(countdownMinutes >= minMinutes && countdownMinutes <= maxMinutes),
       assert(focusMinutes >= 1 && focusMinutes <= maxFocusMinutes),
       assert(
         shortBreakMinutes >= 1 && shortBreakMinutes <= maxShortBreakMinutes,
       ),
       assert(longBreakMinutes >= 1 && longBreakMinutes <= maxLongBreakMinutes),
       assert(
         longBreakInterval >= 1 && longBreakInterval <= maxLongBreakInterval,
       ),
       assert(
         targetFocusRounds >= 1 && targetFocusRounds <= maxTargetFocusRounds,
       );

  // ----- 取值范围（同时供 UI 校验与序列化回落使用）-----

  /// 自定义倒计时下限（分钟）
  static const int minMinutes = 1;

  /// 自定义倒计时上限（24 小时）
  static const int maxMinutes = 24 * 60;

  /// 番茄钟专注时长下限 / 上限
  static const int minFocusMinutes = 1;
  static const int maxFocusMinutes = 180;

  /// 短休息上限
  static const int maxShortBreakMinutes = 60;

  /// 长休息上限
  static const int maxLongBreakMinutes = 120;

  /// 几轮后长休息：上限
  static const int maxLongBreakInterval = 12;

  /// 本任务专注轮数：上限
  static const int maxTargetFocusRounds = 20;

  // ----- 默认值 -----

  /// 倒计时默认 25 分钟
  static const int defaultCountdownMinutes = 25;

  /// 番茄钟默认专注 25 分钟
  static const int defaultFocusMinutes = 25;

  /// 番茄钟默认短休息 5 分钟
  static const int defaultShortBreakMinutes = 5;

  /// 番茄钟默认长休息 15 分钟
  static const int defaultLongBreakMinutes = 15;

  /// 默认每 4 轮长休息
  static const int defaultLongBreakInterval = 4;

  /// 默认本任务只专注 1 轮
  static const int defaultTargetFocusRounds = 1;

  /// 正计时的默认配置：不设目标时长，从 0 往上累计
  static const TaskTimerConfig stopwatch = TaskTimerConfig();

  /// 计时模式
  final TimerMode mode;

  /// 倒计时时长（分钟）
  final int countdownMinutes;

  /// 番茄钟：专注时长（分钟）
  final int focusMinutes;

  /// 番茄钟：短休息（分钟）
  final int shortBreakMinutes;

  /// 番茄钟：长休息（分钟）
  final int longBreakMinutes;

  /// 番茄钟：每完成几轮工作进入长休息
  final int longBreakInterval;

  /// 番茄钟：本任务要做几轮专注，做完就结束本次执行流程
  final int targetFocusRounds;

  /// 倒计时总秒数
  int get countdownSeconds => countdownMinutes * 60;

  /// 是否与默认值完全一致（用于「是否自定义过」的展示）
  bool get isDefault => this == const TaskTimerConfig();

  /// 复制并覆盖部分字段。
  ///
  /// 每个数值都会先夹回合法区间：即使调用方传了 0 或 9999，
  /// 也不会产生一个非法配置把计时流程弄坏。
  TaskTimerConfig copyWith({
    TimerMode? mode,
    int? countdownMinutes,
    int? focusMinutes,
    int? shortBreakMinutes,
    int? longBreakMinutes,
    int? longBreakInterval,
    int? targetFocusRounds,
  }) {
    return TaskTimerConfig(
      mode: mode ?? this.mode,
      countdownMinutes:
          (countdownMinutes ?? this.countdownMinutes).clamp(minMinutes, maxMinutes),
      focusMinutes:
          (focusMinutes ?? this.focusMinutes).clamp(minFocusMinutes, maxFocusMinutes),
      shortBreakMinutes: (shortBreakMinutes ?? this.shortBreakMinutes)
          .clamp(1, maxShortBreakMinutes),
      longBreakMinutes:
          (longBreakMinutes ?? this.longBreakMinutes).clamp(1, maxLongBreakMinutes),
      longBreakInterval:
          (longBreakInterval ?? this.longBreakInterval).clamp(1, maxLongBreakInterval),
      targetFocusRounds:
          (targetFocusRounds ?? this.targetFocusRounds).clamp(1, maxTargetFocusRounds),
    );
  }

  /// 把越界值夹回合法区间。
  ///
  /// 序列化与 UI 兜底都用它，避免一个手滑的 0 把整个计时流程弄坏。
  TaskTimerConfig normalized() {
    return TaskTimerConfig(
      mode: mode,
      countdownMinutes: countdownMinutes.clamp(minMinutes, maxMinutes),
      focusMinutes: focusMinutes.clamp(minFocusMinutes, maxFocusMinutes),
      shortBreakMinutes: shortBreakMinutes.clamp(1, maxShortBreakMinutes),
      longBreakMinutes: longBreakMinutes.clamp(1, maxLongBreakMinutes),
      longBreakInterval: longBreakInterval.clamp(1, maxLongBreakInterval),
      targetFocusRounds: targetFocusRounds.clamp(1, maxTargetFocusRounds),
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'mode': mode.storageValue,
      'countdownMinutes': countdownMinutes,
      'focusMinutes': focusMinutes,
      'shortBreakMinutes': shortBreakMinutes,
      'longBreakMinutes': longBreakMinutes,
      'longBreakInterval': longBreakInterval,
      'targetFocusRounds': targetFocusRounds,
    };
  }

  /// 从 JSON 还原。
  ///
  /// 任何一个字段缺失、类型不对或超出范围，都只会退回该字段的默认值，
  /// 不会抛异常，也不会把整条待办丢掉——这是老版本数据能直接读上来的前提。
  factory TaskTimerConfig.fromJson(Object? json) {
    if (json is! Map) {
      return const TaskTimerConfig();
    }
    return TaskTimerConfig(
      mode:
          TimerMode.fromStorage(json['mode'] as String?) ?? TimerMode.stopwatch,
      countdownMinutes: _intOr(
        json['countdownMinutes'],
        defaultCountdownMinutes,
        minMinutes,
        maxMinutes,
      ),
      focusMinutes: _intOr(
        json['focusMinutes'],
        defaultFocusMinutes,
        1,
        maxFocusMinutes,
      ),
      shortBreakMinutes: _intOr(
        json['shortBreakMinutes'],
        defaultShortBreakMinutes,
        1,
        maxShortBreakMinutes,
      ),
      longBreakMinutes: _intOr(
        json['longBreakMinutes'],
        defaultLongBreakMinutes,
        1,
        maxLongBreakMinutes,
      ),
      longBreakInterval: _intOr(
        json['longBreakInterval'],
        defaultLongBreakInterval,
        1,
        maxLongBreakInterval,
      ),
      targetFocusRounds: _intOr(
        json['targetFocusRounds'],
        defaultTargetFocusRounds,
        1,
        maxTargetFocusRounds,
      ),
    );
  }

  static int _intOr(Object? value, int fallback, int min, int max) {
    if (value is int) {
      return value.clamp(min, max);
    }
    if (value is num) {
      return value.toInt().clamp(min, max);
    }
    if (value is String) {
      final int? parsed = int.tryParse(value);
      if (parsed != null) {
        return parsed.clamp(min, max);
      }
    }
    return fallback;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is TaskTimerConfig &&
        other.mode == mode &&
        other.countdownMinutes == countdownMinutes &&
        other.focusMinutes == focusMinutes &&
        other.shortBreakMinutes == shortBreakMinutes &&
        other.longBreakMinutes == longBreakMinutes &&
        other.longBreakInterval == longBreakInterval &&
        other.targetFocusRounds == targetFocusRounds;
  }

  @override
  int get hashCode => Object.hash(
    mode,
    countdownMinutes,
    focusMinutes,
    shortBreakMinutes,
    longBreakMinutes,
    longBreakInterval,
    targetFocusRounds,
  );

  @override
  String toString() =>
      'TaskTimerConfig(mode: ${mode.storageValue}, '
      'countdown: $countdownMinutes, focus: $focusMinutes, '
      'short: $shortBreakMinutes, long: $longBreakMinutes, '
      'interval: $longBreakInterval, rounds: $targetFocusRounds)';
}
