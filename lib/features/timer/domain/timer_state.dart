import 'package:material_ui/material_ui.dart';

import '../r2/focus_activity_ledger.dart';
import 'pomodoro_phase.dart';
import '../../../shared/models/plan_focus_link.dart';
import 'timer_mode.dart';
import 'timer_status.dart';

/// 计时器的完整状态快照（不可变）。
///
/// 设计要点：
/// - **只存时间戳，不存「剩余秒数」**：`accumulatedSeconds` 是「已经凝固的累计秒数」，
///   `startedAt` 是「当前这段运行区间的起点」。真正经过多久由
///   `elapsedSeconds(now)` 现算，因此切后台、进程被杀都不会丢时间。
/// - 暂停 = 把当前区间结算进 `accumulatedSeconds`，并把 `startedAt` 清空；
///   继续 = 重新记一个 `startedAt`。不会出现「从零重新计时」。
/// - `completionHandled` 用于去重：倒计时归零、番茄钟工作阶段结束都只结算一次。
@immutable
class TimerState {
  const TimerState({
    required this.mode,
    required this.status,
    required this.phase,
    required this.targetSeconds,
    required this.accumulatedSeconds,
    this.startedAt,
    this.completedWorkRounds = 0,
    this.completionHandled = false,
    this.resultSeconds,
    this.taskId,
    this.taskTitle,
    this.sessionStartedAt,
    this.planLink,
    this.focusIntervals,
  });

  /// 全新状态：正计时、未开始
  factory TimerState.initial() {
    return TimerState(
      mode: TimerMode.stopwatch,
      status: TimerStatus.idle,
      phase: PomodoroPhase.work,
      targetSeconds: 0,
      accumulatedSeconds: 0,
      focusIntervals: const [],
    );
  }

  final TimerMode mode;
  final TimerStatus status;

  /// 番茄钟当前阶段（其它模式下恒为 [PomodoroPhase.work]）
  final PomodoroPhase phase;

  /// 目标时长（秒）。正计时为 0，倒计时 / 番茄钟为当前阶段的目标
  final int targetSeconds;

  /// 已经凝固的累计秒数（不含正在运行的这一小段）
  final int accumulatedSeconds;

  /// 当前运行区间的起点；暂停 / 未开始时为 null
  final DateTime? startedAt;

  /// 番茄钟已完整完成的工作轮数
  final int completedWorkRounds;

  /// 本次是否已经结算过，防止重复触发完成事件
  final bool completionHandled;

  /// 结束时的定格秒数（正计时 = 实际时长，倒计时 = 已专注时长，番茄钟 = 阶段时长）
  final int? resultSeconds;

  /// 关联的待办 id
  final String? taskId;

  /// 关联待办的标题快照（任务被删除后仍能说明当时在做什么）
  final String? taskTitle;

  /// 本次专注会话真正开始的时间（第一次点「开始」的时刻）。
  ///
  /// 与 [startedAt] 的区别：[startedAt] 是「当前这段运行区间」的起点，
  /// 暂停继续会换一个新的；这里始终指向这一段专注的开头，
  /// 结算时用来写历史记录的起始时间与归属日期。
  final DateTime? sessionStartedAt;
  final PlanFocusLink? planLink;

  /// Closed running segments; null means the snapshot predates measurement or
  /// an observed wall-clock rollback made absolute placement unreliable.
  final List<FocusActivityInterval>? focusIntervals;

  /// 本次已经过去多少秒（基于时间戳现算）
  ///
  /// 系统时间被手动往回改时，差值可能为负，这里按 0 处理，
  /// 保证计时不会倒退。
  int elapsedSeconds(DateTime now) {
    int elapsed = accumulatedSeconds;
    final DateTime? start = startedAt;
    if (status == TimerStatus.running && start != null) {
      final int delta = now.difference(start).inSeconds;
      if (delta > 0) {
        elapsed += delta;
      }
    }
    if (elapsed < 0) {
      return 0;
    }
    // 倒计时 / 番茄钟不允许超过目标时长，避免界面出现负数或超出刻度
    if (mode != TimerMode.stopwatch &&
        targetSeconds > 0 &&
        elapsed > targetSeconds) {
      return targetSeconds;
    }
    return elapsed;
  }

  /// 卡片上要显示的数字（秒）
  int displaySeconds(DateTime now) {
    switch (status) {
      case TimerStatus.finished:
        return resultSeconds ?? 0;
      case TimerStatus.idle:
      case TimerStatus.running:
      case TimerStatus.paused:
        if (mode == TimerMode.stopwatch) {
          return elapsedSeconds(now);
        }
        final int remaining = targetSeconds - elapsedSeconds(now);
        return remaining > 0 ? remaining : 0;
    }
  }

  /// 倒计时 / 番茄钟是否已经到点
  bool isExpired(DateTime now) {
    if (mode == TimerMode.stopwatch || targetSeconds <= 0) {
      return false;
    }
    return elapsedSeconds(now) >= targetSeconds;
  }

  /// 是否有关联的待办
  bool get hasTask => taskId != null;

  TimerState copyWith({
    TimerMode? mode,
    TimerStatus? status,
    PomodoroPhase? phase,
    int? targetSeconds,
    int? accumulatedSeconds,
    Object? startedAt = _unset,
    int? completedWorkRounds,
    bool? completionHandled,
    Object? resultSeconds = _unset,
    Object? taskId = _unset,
    Object? taskTitle = _unset,
    Object? sessionStartedAt = _unset,
    Object? planLink = _unset,
    Object? focusIntervals = _unset,
  }) {
    return TimerState(
      mode: mode ?? this.mode,
      status: status ?? this.status,
      phase: phase ?? this.phase,
      targetSeconds: targetSeconds ?? this.targetSeconds,
      accumulatedSeconds: accumulatedSeconds ?? this.accumulatedSeconds,
      startedAt: identical(startedAt, _unset)
          ? this.startedAt
          : startedAt as DateTime?,
      completedWorkRounds: completedWorkRounds ?? this.completedWorkRounds,
      completionHandled: completionHandled ?? this.completionHandled,
      resultSeconds: identical(resultSeconds, _unset)
          ? this.resultSeconds
          : resultSeconds as int?,
      taskId: identical(taskId, _unset) ? this.taskId : taskId as String?,
      taskTitle: identical(taskTitle, _unset)
          ? this.taskTitle
          : taskTitle as String?,
      focusIntervals: identical(focusIntervals, _unset)
          ? this.focusIntervals
          : focusIntervals as List<FocusActivityInterval>?,
      planLink: identical(planLink, _unset)
          ? this.planLink
          : planLink as PlanFocusLink?,
      sessionStartedAt: identical(sessionStartedAt, _unset)
          ? this.sessionStartedAt
          : sessionStartedAt as DateTime?,
    );
  }

  static const Object _unset = Object();

  // ---------------------------------------------------------------------------
  // 序列化
  // ---------------------------------------------------------------------------

  /// 存进 SharedPreferences 的键名
  static const String storageKey = 'focus_flow.active_timer';

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'mode': mode.storageValue,
      'status': status.storageValue,
      'phase': phase.storageValue,
      'target': targetSeconds,
      'accumulated': accumulatedSeconds,
      'startedAt': startedAt?.millisecondsSinceEpoch,
      'rounds': completedWorkRounds,
      'handled': completionHandled,
      'result': resultSeconds,
      'taskId': taskId,
      'taskTitle': taskTitle,
      'sessionStart': sessionStartedAt?.millisecondsSinceEpoch,
      if (focusIntervals != null)
        'focusIntervals': [for (final span in focusIntervals!) span.toJson()],
      if (planLink != null) 'r2PlanLink': planLink!.toJson(),
    };
  }

  /// 从本地数据还原。
  ///
  /// 任何字段缺失、类型不对、超出合理范围，一律返回 null，
  /// 由调用方回到「空闲」状态而不是带着半截数据运行。
  static TimerState? fromJson(Map<String, Object?> json) {
    final TimerMode? mode = TimerMode.fromStorage(json['mode'] as String?);
    final TimerStatus? status = TimerStatus.fromStorage(
      json['status'] as String?,
    );
    final PomodoroPhase? phase = PomodoroPhase.fromStorage(
      json['phase'] as String?,
    );
    if (mode == null || status == null || phase == null) {
      return null;
    }

    final int? target = _asInt(json['target']);
    final int? accumulated = _asInt(json['accumulated']);
    if (target == null || accumulated == null) {
      return null;
    }
    if (target < 0 || target > maxTargetSeconds) {
      return null;
    }
    if (accumulated < 0 || accumulated > maxTargetSeconds) {
      return null;
    }

    final int? rounds = _asInt(json['rounds']);
    if (rounds == null || rounds < 0 || rounds > _maxRounds) {
      return null;
    }

    final int? startedMs = _asInt(json['startedAt']);
    final int? result = json.containsKey('result')
        ? _asInt(json['result'])
        : null;
    if (json['result'] != null && result == null) {
      return null;
    }

    // 运行中必须有起点，否则时间无法推算
    if (status == TimerStatus.running && startedMs == null) {
      return null;
    }
    if (startedMs != null && startedMs <= 0) {
      return null;
    }

    final Object? taskId = json['taskId'];
    final Object? taskTitle = json['taskTitle'];
    final int? sessionStartMs = _asInt(json['sessionStart']);
    if (json['sessionStart'] != null && sessionStartMs == null) {
      return null;
    }
    if (taskId != null && taskId is! String) {
      return null;
    }
    if (taskTitle != null && taskTitle is! String) {
      return null;
    }

    return TimerState(
      mode: mode,
      status: status,
      phase: phase,
      targetSeconds: target,
      accumulatedSeconds: accumulated,
      startedAt: startedMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(startedMs),
      completedWorkRounds: rounds,
      completionHandled: json['handled'] == true,
      resultSeconds: result,
      taskId: taskId as String?,
      taskTitle: taskTitle as String?,
      planLink: PlanFocusLink.fromJson(json['r2PlanLink']),
      focusIntervals: FocusActivityInterval.decode(
        json['focusIntervals'],
        expectedSeconds: accumulated,
      ),
      sessionStartedAt: sessionStartMs == null || sessionStartMs <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(sessionStartMs),
    );
  }

  /// 最长 24 小时，与自定义倒计时上限一致
  static const int maxTargetSeconds = 24 * 60 * 60;

  /// 轮数上限只是为了防止脏数据，正常一天不会到这个量级
  static const int _maxRounds = 10000;

  static int? _asInt(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return null;
  }
}
