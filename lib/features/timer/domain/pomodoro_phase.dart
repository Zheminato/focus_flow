/// 番茄钟的三个阶段。
///
/// 经典规则（默认时长，见 [PomodoroRules]）：
/// 工作 25 分钟 → 短休息 5 分钟，每完成 4 轮工作后换成 15 分钟长休息。
enum PomodoroPhase {
  work('work'),

  shortBreak('shortBreak'),

  longBreak('longBreak');

  const PomodoroPhase(this.storageValue);

  final String storageValue;

  static PomodoroPhase? fromStorage(String? value) {
    for (final PomodoroPhase phase in PomodoroPhase.values) {
      if (phase.storageValue == value) {
        return phase;
      }
    }
    return null;
  }

  /// 是否是休息阶段
  bool get isBreak => this != PomodoroPhase.work;
}

/// 番茄钟规则常量。
///
/// 时长写在代码里而不是设置项里：V0.3.1 先保证规则正确，
/// 自定义时长留到后续版本，避免一次改动牵扯太多状态。
class PomodoroRules {
  const PomodoroRules._();

  /// 工作时长（分钟）
  static const int workMinutes = 25;

  /// 短休息时长（分钟）
  static const int shortBreakMinutes = 5;

  /// 长休息时长（分钟）
  static const int longBreakMinutes = 15;

  /// 每完成几轮工作进入长休息
  static const int roundsPerLongBreak = 4;

  /// 某个阶段的默认时长（秒）
  static int secondsOf(PomodoroPhase phase) {
    return switch (phase) {
      PomodoroPhase.work => workMinutes * 60,
      PomodoroPhase.shortBreak => shortBreakMinutes * 60,
      PomodoroPhase.longBreak => longBreakMinutes * 60,
    };
  }

  /// 根据已完成轮数决定接下来该休息多久：
  /// 第 4、8、12… 轮之后是长休息，其余是短休息。
  static PomodoroPhase breakAfter(int completedRounds) {
    if (completedRounds > 0 &&
        completedRounds % roundsPerLongBreak == 0) {
      return PomodoroPhase.longBreak;
    }
    return PomodoroPhase.shortBreak;
  }
}
