import '../../shared/models/plan_entry.dart';
import '../timer/data/timer_surface_channel.dart';

/// 计划提醒的排程。
///
/// 提醒不是「每秒检查一次」，而是**一次性排到系统闹钟里**：
/// 每个计划实例的开始前提醒与到期提醒各占一个稳定的通知 id，
/// 改时间就重排、删计划就取消。这样即使应用被系统回收，提醒照样会响。
///
/// id 生成用稳定的 FNV-1a 哈希，而不是 `String.hashCode`：
/// 后者不保证跨进程 / 跨版本一致，重启后排程与取消会对不上。
class PlanReminderScheduler {
  const PlanReminderScheduler(this._channel);

  final TimerSurfaceChannel _channel;

  /// 一个计划实例最多两条提醒（开始前 / 到期），用最低位区分
  static int reminderIdFor(String planId, {required bool due}) {
    final int hash = _stableHash(planId) & 0x3FFF; // 14 位
    return (hash << 1) | (due ? 1 : 0);
  }

  static int _stableHash(String value) {
    int hash = 0x811c9dc5;
    for (final int code in value.codeUnits) {
      hash ^= code;
      hash = (hash * 0x01000193) & 0x7FFFFFFF;
    }
    return hash;
  }

  /// 全部重排。返回实际排上的提醒条数。
  ///
  /// 先整体撤掉再排：计划可能被删、被改时间、被归档，
  /// 增量对比的复杂度和出错面都比「全量重排」大得多，而这里的数据量很小。
  Future<int> reschedule(
    List<PlanEntry> plans, {
    required bool enabled,
    DateTime? now,
  }) async {
    await _channel.cancelAllPlanReminders();
    if (!enabled) {
      return 0;
    }
    final DateTime current = now ?? DateTime.now();
    int scheduled = 0;
    for (final PlanEntry plan in plans) {
      if (!plan.scheduled || plan.archived || plan.isDone) {
        continue;
      }
      if (plan.hasLeadReminder) {
        final DateTime at = plan.at.subtract(
          Duration(minutes: plan.remindBeforeMinutes),
        );
        if (at.isAfter(current)) {
          await _channel.schedulePlanReminder(
            id: reminderIdFor(plan.id, due: false),
            at: at,
            title: plan.title,
            text: '${_leadLabel(plan.remindBeforeMinutes)}开始 · ${_hhmm(plan.at)}',
            bigText: _bigText(plan, lead: true),
            planId: plan.id,
          );
          scheduled++;
        }
      }
      if (plan.remindDue) {
        final DateTime at = plan.endAt ?? plan.at;
        if (at.isAfter(current)) {
          await _channel.schedulePlanReminder(
            id: reminderIdFor(plan.id, due: true),
            at: at,
            title: plan.title,
            text: '已到计划时间 · ${_hhmm(plan.at)}',
            bigText: _bigText(plan, lead: false),
            planId: plan.id,
          );
          scheduled++;
        }
      }
    }
    return scheduled;
  }

  static String _leadLabel(int minutes) {
    if (minutes == 0) {
      return '现在';
    }
    if (minutes % 60 == 0) {
      return '${minutes ~/ 60} 小时后';
    }
    return '$minutes 分钟后';
  }

  static String _hhmm(DateTime at) {
    final String hour = at.hour.toString().padLeft(2, '0');
    final String minute = at.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  static String _bigText(PlanEntry plan, {required bool lead}) {
    final StringBuffer buffer = StringBuffer();
    buffer.write(lead ? '计划即将开始：' : '计划时间已到：');
    buffer.write(plan.title);
    buffer.write('\n时间：');
    buffer.write(_hhmm(plan.at));
    if (plan.hasSpan) {
      buffer.write(' - ');
      buffer.write(_hhmm(plan.endAt!));
    }
    final String note = plan.note.trim();
    if (note.isNotEmpty) {
      buffer.write('\n备注：');
      buffer.write(note);
    }
    return buffer.toString();
  }
}
