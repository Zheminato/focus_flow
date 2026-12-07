import 'package:material_ui/material_ui.dart';

import '../../shared/utils/time_compat.dart';

import '../../features/timer/domain/timer_mode.dart';
import '../../features/timer/r2/focus_activity_ledger.dart';
import 'plan_focus_link.dart';

/// 一次专注为什么结束。
///
/// 这三个值直接落库，改动会影响历史数据，新增时只能追加。
enum FocusEndReason {
  /// 倒计时归零 / 番茄钟工作阶段做满：目标达成
  targetReached('targetReached'),

  /// 用户提前点了「结束本次」：时长有效，但没做满目标
  earlyStop('earlyStop'),

  /// 番茄钟工作阶段中途放弃 / 重置：记录已投入的时间，不算完成
  abandoned('abandoned');

  const FocusEndReason(this.storageValue);

  /// 数据库里存的字符串
  final String storageValue;

  /// 是否算作「完成的一次专注」
  bool get isCompleted => this == FocusEndReason.targetReached;

  /// 从数据库读回，非法值按 [earlyStop] 处理（保守：不误判成完成）
  static FocusEndReason fromStorage(String? value) {
    for (final FocusEndReason reason in FocusEndReason.values) {
      if (reason.storageValue == value) {
        return reason;
      }
    }
    return FocusEndReason.earlyStop;
  }
}

/// 一条真实的专注记录。
///
/// 与 V0.4.0 的演示数据不同，这份数据来自计时内核的结算，落进 SQLite 的
/// `focus_sessions` 表，统计页面只读这里。
///
/// 三条不能让步的规则：
/// 1. [taskTitleSnapshot] 是**快照**：计时项被改名或删除后，历史记录仍然显示
///    当时的名称；
/// 2. [actualFocusSeconds] 只统计真正在专注的秒数，暂停与休息都不算；
/// 3. [id] 由「任务 + 会话开始时间 + 模式 + 轮次」确定性生成，
///    同一段专注重复结算也只会有一条记录（幂等）。
@immutable
class FocusSession {
  const FocusSession({
    required this.id,
    required this.taskTitleSnapshot,
    required this.mode,
    required this.startedAt,
    required this.endedAt,
    required this.actualFocusSeconds,
    required this.targetSeconds,
    required this.completionReason,
    this.taskId,
    this.groupId,
    this.planLink,
    this.focusIntervals,
    this.pomodoroCompletedRounds = 0,
    required this.createdAt,
  });

  final String id;

  /// 关联的计时项 id；计时项被删除后这里可能指向一个不存在的 id
  final String? taskId;

  /// 结算当时的任务名称快照
  final String taskTitleSnapshot;

  final TimerMode mode;

  /// 会话开始时间（用户第一次点开始的时间）
  final DateTime startedAt;

  /// 会话结束时间（结算时间）
  final DateTime endedAt;

  /// 真正专注的秒数（暂停、休息都不计入）
  final int actualFocusSeconds;

  /// 本次会话的目标秒数；正计时为 0
  final int targetSeconds;

  /// 结束原因
  final FocusEndReason completionReason;

  /// 番茄钟结束时已完成的轮数
  final int pomodoroCompletedRounds;

  /// 所属计时集（不是从计时集启动时为 null）
  final String? groupId;
  final PlanFocusLink? planLink;

  /// Null on older records whose pause placement was not captured.
  final List<FocusActivityInterval>? focusIntervals;

  final DateTime createdAt;

  /// 是否算完成的一次专注
  bool get isCompleted => completionReason.isCompleted;

  /// 实际专注时长
  Duration get duration => Duration(seconds: actualFocusSeconds);

  /// 归属日期（按开始时间，只保留年月日）
  DateTime get day => DateUtils.dateOnly(startedAt);

  /// 生成确定性 id，保证同一段专注重复结算也只写一条。
  ///
  /// [roundIndex] 让番茄钟同一个会话里的每一轮工作阶段各自独立。
  static String buildId({
    required String? taskId,
    required DateTime sessionStartedAt,
    required TimerMode mode,
    int roundIndex = 0,
  }) {
    final String task = (taskId == null || taskId.isEmpty) ? 'free' : taskId;
    return 'fs_${task}_${sessionStartedAt.millisecondsSinceEpoch}_'
        '${mode.storageValue}_$roundIndex';
  }

  /// 备份用：这一条记录在 JSON 里的样子。
  ///
  /// 字段名与数据库列名保持一致的语意，时间用 ISO 字符串（可读、无时区歧义）。
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'taskId': taskId,
      'taskTitleSnapshot': taskTitleSnapshot,
      'mode': mode.storageValue,
      'startedAt': startedAt.toUtc().toIso8601String(),
      'endedAt': endedAt.toUtc().toIso8601String(),
      'actualFocusSeconds': actualFocusSeconds,
      'targetSeconds': targetSeconds,
      'completionReason': completionReason.storageValue,
      'pomodoroCompletedRounds': pomodoroCompletedRounds,
      'groupId': groupId,
      if (planLink != null) 'r2PlanLink': planLink!.toJson(),
      if (focusIntervals != null)
        'focusIntervals': [for (final span in focusIntervals!) span.toJson()],
      'createdAt': createdAt.toUtc().toIso8601String(),
    };
  }

  /// 从备份 JSON 还原。
  ///
  /// 返回 null 表示这条记录不可用（缺字段 / 时间解析失败），
  /// 由备份校验阶段统一拒绝，不做「悄悄少一条」。
  static FocusSession? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final Object? id = json['id'];
    final Object? title = json['taskTitleSnapshot'];
    if (id is! String || id.isEmpty || title is! String) {
      return null;
    }
    final DateTime? startedAt = _dateOrNull(json['startedAt']);
    final DateTime? endedAt = _dateOrNull(json['endedAt']);
    final DateTime? createdAt = _dateOrNull(json['createdAt']) ?? startedAt;
    if (startedAt == null || endedAt == null || createdAt == null) {
      return null;
    }
    final Object? seconds = json['actualFocusSeconds'];
    if (seconds is! num || seconds < 0) {
      return null;
    }
    final List<FocusActivityInterval>? intervals = FocusActivityInterval.decode(
      json['focusIntervals'],
      expectedSeconds: seconds.toInt(),
    );
    if (json['focusIntervals'] != null && intervals == null) return null;
    if (intervals != null &&
        intervals.isNotEmpty &&
        (intervals.first.start.isBefore(startedAt) ||
            intervals.last.end.isAfter(endedAt)))
      return null;
    return FocusSession(
      id: id,
      focusIntervals: intervals,
      taskId: json['taskId'] is String && (json['taskId']! as String).isNotEmpty
          ? json['taskId']! as String
          : null,
      taskTitleSnapshot: title,
      mode:
          TimerMode.fromStorage(json['mode'] as String?) ?? TimerMode.stopwatch,
      startedAt: startedAt,
      endedAt: endedAt,
      actualFocusSeconds: seconds.toInt(),
      targetSeconds: json['targetSeconds'] is num
          ? (json['targetSeconds']! as num).toInt()
          : 0,
      completionReason: FocusEndReason.fromStorage(
        json['completionReason'] as String?,
      ),
      pomodoroCompletedRounds: json['pomodoroCompletedRounds'] is num
          ? (json['pomodoroCompletedRounds']! as num).toInt()
          : 0,
      groupId:
          json['groupId'] is String && (json['groupId']! as String).isNotEmpty
          ? json['groupId']! as String
          : null,
      createdAt: createdAt,
      planLink: PlanFocusLink.fromJson(json['r2PlanLink']),
    );
  }

  static DateTime? _dateOrNull(Object? value) {
    if (value is String) {
      return parseCompatDateTime(value);
    }
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    return null;
  }

  /// 把一段专注按真实时间段拆到各个自然日。
  ///
  /// 跨午夜的专注（23:40 开始、00:20 结束）应该两边各算一部分，
  /// 而不是整段压在某一天上。这里按「墙钟时间占比」分配实际专注秒数：
  /// 全程没暂停时是精确值；中间暂停过的话，暂停时间本来就不在
  /// [actualFocusSeconds] 里，只会让分配比例略有偏差，总量始终正确。
  Map<DateTime, int> splitByDay() {
    final Map<DateTime, int> result = <DateTime, int>{};
    final int total = actualFocusSeconds;
    if (total <= 0) {
      return result;
    }
    final measured = focusIntervals;
    if (measured != null) {
      for (final span in measured) {
        for (
          var day = DateUtils.dateOnly(span.start.toLocal());
          day.isBefore(span.end);
        ) {
          final next = DateTime(day.year, day.month, day.day + 1);
          _add(result, day, span.secondsInside(day, next));
          day = next;
        }
      }
      return result;
    }

    // Compatibility estimate only: legacy records do not encode where the
    // pauses occurred. The statistics UI labels this source as estimated.
    final DateTime start = startedAt.toLocal();
    final DateTime end = endedAt.isAfter(start) ? endedAt.toLocal() : start;
    final int span = end.difference(start).inSeconds;

    // 时长极短或时间戳异常：整段算在开始那天
    if (span <= 0) {
      _add(result, DateUtils.dateOnly(start), total);
      return result;
    }

    DateTime cursor = start;
    while (cursor.isBefore(end)) {
      final DateTime day = DateUtils.dateOnly(cursor);
      final DateTime dayEnd = DateTime(day.year, day.month, day.day + 1);
      final DateTime segmentEnd = end.isBefore(dayEnd) ? end : dayEnd;
      final int segmentSeconds = segmentEnd.difference(cursor).inSeconds;
      final int share = segmentEnd == end
          ? total - result.values.fold<int>(0, (int a, int b) => a + b)
          : (total * segmentSeconds / span).round();
      _add(result, day, share > 0 ? share : 0);
      cursor = segmentEnd;
    }
    return result;
  }

  static void _add(Map<DateTime, int> target, DateTime day, int seconds) {
    if (seconds <= 0) {
      return;
    }
    target.update(day, (int value) => value + seconds, ifAbsent: () => seconds);
  }
}

/// 某一天的专注汇总。
@immutable
class DailyFocus {
  const DailyFocus({required this.day, required this.seconds});

  final DateTime day;

  /// 当天专注秒数
  final int seconds;

  /// 当天专注分钟数（四舍五入，仅用于展示）
  int get minutes => (seconds / 60).round();
}

/// 某个月的专注汇总。
@immutable
class MonthlyFocus {
  const MonthlyFocus({required this.month, required this.seconds});

  /// 该月 1 号 0 点
  final DateTime month;

  final int seconds;

  int get minutes => (seconds / 60).round();
}
