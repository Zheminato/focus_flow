import '../../app/copy/app_copy.dart';
import '../../features/timer/domain/timer_mode.dart';
import '../models/task_timer_config.dart';

/// 一条待办的计时摘要，例如「正计时」「倒计时 · 45 分钟」「番茄钟 · 专注 25 分钟」。
///
/// 卡片、列表、选择弹窗都用同一份拼法，避免各处口径不一致。
String taskTimerSummary(AppCopy copy, TaskTimerConfig config) {
  return switch (config.mode) {
    TimerMode.stopwatch => copy.timerModeStopwatch,
    TimerMode.countdown =>
      '${copy.timerModeCountdown} · '
          '${copy.timerSummaryMinutes(config.countdownMinutes)}',
    TimerMode.pomodoro =>
      '${copy.timerModePomodoro} · '
          '${copy.timerSummaryFocus(config.focusMinutes)}',
  };
}
