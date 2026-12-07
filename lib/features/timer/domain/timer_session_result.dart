import 'package:material_ui/material_ui.dart';

import '../../../shared/models/focus_session.dart';
import '../../../shared/models/plan_focus_link.dart';
import '../r2/focus_activity_ledger.dart';
import 'pomodoro_phase.dart';
import 'timer_mode.dart';

/// 一次「真正结束」的专注结果。
///
/// 计时内核结算后产出，由 `AppState` 转成 [FocusSession] 写进数据库。
/// 这里不直接依赖仓储，内核只管「发生了什么事」。
@immutable
class TimerSessionResult {
  const TimerSessionResult({
    required this.mode,
    required this.seconds,
    required this.phase,
    required this.completedRounds,
    this.taskId,
    this.taskTitle,
    this.startedAt,
    this.targetSeconds = 0,
    this.reason = FocusEndReason.targetReached,
    this.groupId,
    this.planLink,
    this.focusIntervals,
  });

  final TimerMode mode;

  /// 本次实际专注的秒数
  final int seconds;

  /// 番茄钟阶段（其它模式恒为 [PomodoroPhase.work]）
  final PomodoroPhase phase;

  /// 结束时累计完成的番茄轮数
  final int completedRounds;

  final String? taskId;
  final String? taskTitle;

  /// 这段专注真正开始的时间（用于历史记录的日期归属）
  final DateTime? startedAt;

  /// 本次目标时长（秒），正计时为 0
  final int targetSeconds;

  /// 为什么结束：做满目标 / 提前结束 / 中途放弃
  final FocusEndReason reason;

  /// 所属计时集 id（不是从计时集启动时为 null）
  final String? groupId;
  final PlanFocusLink? planLink;
  final List<FocusActivityInterval>? focusIntervals;

  /// 换算成分钟，不足 1 分钟按 1 分钟计（用于统计累加）
  int get minutes {
    if (seconds <= 0) {
      return 0;
    }
    final int value = (seconds / 60).round();
    return value < 1 ? 1 : value;
  }
}
