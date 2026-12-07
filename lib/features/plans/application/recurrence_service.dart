import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/plan_repository.dart';
import '../../../data/repositories/plan_series_repository.dart';
import '../../../shared/models/plan_entry.dart';
import '../../../shared/models/plan_series.dart';
import '../../../shared/models/quadrant.dart';
import '../../../shared/models/recurrence_rule.dart';

/// 重复计划的实例生成与维护。
///
/// 这一层只做「把规则落成 plans 表里的行」，不碰 UI，也不改系列本身的字段
/// （唯一例外是归档时补 updatedAt）。
///
/// 三条不变量：
/// 1. **幂等**：同一系列同一槽位只会有一行。实例 id 由 seriesId + 槽位键
///    确定性推出，写入时还有唯一索引兜底；
/// 2. **不重置历史**：生成只插入缺失的槽位，绝不覆盖已有行的完成状态；
/// 3. **不复活被删的期**：删掉某一期会在 plan_exceptions 里留一条 skipped，
///    之后无论生成多少次都不会再插回来。
class RecurrenceService {
  RecurrenceService(this._plans, this._series);

  final PlanRepository _plans;
  final PlanSeriesRepository _series;

  /// 默认向前生成多远（天）。日历翻到更远的月份时会再按可视范围补。
  static const int forwardHorizonDays = 120;

  /// 默认向后生成多远（天）。留一点历史，方便回看刚过去的重复计划。
  static const int backwardHorizonDays = 30;

  /// 按默认窗口补齐所有系列的实例，返回新增条数。
  int ensureDefault({DateTime? now}) {
    final DateTime today = DateUtils.dateOnly(now ?? DateTime.now());
    return ensureRange(
      today.subtract(const Duration(days: backwardHorizonDays)),
      today.add(const Duration(days: forwardHorizonDays)),
      now: now,
    );
  }

  /// 补齐 [from, to] 窗口内所有系列的实例，返回新增条数。
  int ensureRange(DateTime from, DateTime to, {DateTime? now}) {
    int inserted = 0;
    for (final PlanSeries series in _series.readAll()) {
      if (series.archived) {
        continue;
      }
      inserted += ensureSeries(series, from, to, now: now);
    }
    return inserted;
  }

  /// 补齐单个系列在窗口内的实例。
  int ensureSeries(
    PlanSeries series,
    DateTime from,
    DateTime to, {
    DateTime? now,
  }) {
    if (series.archived) {
      return 0;
    }
    final Set<String> skipped = _series.skippedKeys(series.id);
    final List<DateTime> days = series.rule.occurrencesBetween(
      series.startAt,
      from,
      to,
    );

    int inserted = 0;
    for (final DateTime day in days) {
      final String key = occurrenceKeyOf(day);
      if (skipped.contains(key)) {
        continue;
      }
      final String id = PlanSeries.occurrenceIdFor(series.id, key);
      if (_plans.findById(id) != null) {
        continue;
      }
      if (_plans.insertIfAbsent(series.buildOccurrence(day, now: now))) {
        inserted++;
      }
    }
    return inserted;
  }

  /// 新建一个重复系列，并立刻生成窗口内的实例。
  ///
  /// [startAt] 既是首期时刻，也是规则的锚点日期。
  PlanSeries createSeries({
    required String id,
    required String title,
    required DateTime startAt,
    required RecurrenceRule rule,
    DateTime? endAt,
    String note = '',
    Quadrant? quadrant,
    bool allDay = false,
    int remindBeforeMinutes = PlanEntry.remindOff,
    bool remindDue = false,
    List<String> tagIds = const <String>[],
    DateTime? now,
  }) {
    final DateTime stamp = now ?? DateTime.now();
    final PlanSeries series = PlanSeries(
      id: id,
      title: title,
      startAt: startAt,
      endAt: endAt,
      allDay: allDay,
      note: note,
      quadrant: quadrant,
      rule: rule,
      remindBeforeMinutes: remindBeforeMinutes,
      remindDue: remindDue,
      tagIds: tagIds,
      createdAt: stamp,
      updatedAt: stamp,
    );
    _series.insert(series);
    // 首期必须存在：用户刚建完就应该在日历上看到它
    ensureSeries(
      series,
      DateUtils.dateOnly(startAt),
      DateUtils.dateOnly(startAt),
    );
    ensureSeries(
      series,
      DateUtils.dateOnly(startAt),
      DateUtils.dateOnly(stamp).add(const Duration(days: forwardHorizonDays)),
      now: stamp,
    );
    return series;
  }

  /// 修改整个系列。
  ///
  /// 处理顺序：
  /// 1. 更新系列规则；
  /// 2. 删掉「未来 + 未完成 + 非单独修改」的实例，按新规则重生成；
  /// 3. 历史实例（已完成 / 已过去）一律不动，完成记录因此不会丢；
  /// 4. 被单独改过的那几期（isException）也不动，不会被静默覆盖；
  /// 5. 归类变化就地补到今天及之后仍留着的实例上：今天这一期往往已经
  ///    「过去」（上午的计划，晚上改归类），不会被第 2 步删掉重生成，
  ///    只靠重生成会出现「改了整条系列的象限，今天格子里还在老位置」。
  ///
  /// 已完成的历史期不改归类：那是既成事实，改了也只是让历史记录错位。
  int applySeriesEdit(PlanSeries updated, {DateTime? now}) {
    final DateTime stamp = now ?? DateTime.now();
    final PlanSeries saved = updated.copyWith(updatedAt: stamp);
    _series.update(saved);

    for (final PlanEntry plan in _plans.bySeries(saved.id)) {
      if (plan.isException || plan.isDone) {
        continue;
      }
      if (plan.at.isBefore(stamp)) {
        continue;
      }
      _plans.delete(plan.id);
    }

    _syncQuadrant(saved, stamp);

    return ensureSeries(
      saved,
      DateUtils.dateOnly(stamp)
          .subtract(const Duration(days: backwardHorizonDays)),
      DateUtils.dateOnly(stamp).add(const Duration(days: forwardHorizonDays)),
      now: stamp,
    );
  }

  /// 把系列当前归类补给留下来的实例（跳过已完成的与被单独改过的）。
  int _syncQuadrant(PlanSeries series, DateTime stamp) {
    int changed = 0;
    for (final PlanEntry plan in _plans.bySeries(series.id)) {
      if (plan.isException || plan.isDone) {
        continue;
      }
      if (plan.quadrant == series.quadrant) {
        continue;
      }
      _plans.update(
        plan.copyWith(quadrant: series.quadrant, updatedAt: stamp),
      );
      changed++;
    }
    return changed;
  }

  /// 删除某一期（只删这一次）。
  ///
  /// 除了删掉这一行，还要留一条 skipped 记录：否则下次进日历
  /// 生成器会认为「这一期还缺」，又把它插回来。
  void skipOccurrence(PlanEntry plan) {
    final String? seriesId = plan.seriesId;
    final String? key = plan.occurrenceKey;
    if (seriesId != null && key != null) {
      _series.markSkipped(seriesId, key);
    }
    _plans.delete(plan.id);
  }

  /// 移动 / 修改某一期：保留槽位键，只改实际时间，并标记为例外。
  ///
  /// 槽位键不变是「移动后原日期不再生成」的关键。
  void moveOccurrence(
    PlanEntry plan, {
    required DateTime newStart,
    DateTime? newEnd,
  }) {
    final Duration? span = plan.hasSpan
        ? plan.endAt!.difference(plan.at)
        : null;
    _plans.update(
      plan.copyWith(
        at: newStart,
        endAt: newEnd ?? (span == null ? null : newStart.add(span)),
        isException: plan.isRecurring || plan.isException,
        updatedAt: DateTime.now(),
      ),
    );
  }

  /// 归档整个系列：停止生成未来实例。
  ///
  /// 未来还没完成的那几期一并撤掉，否则归档后日历上仍然挂着一串
  /// 永远不会提醒的计划；已完成的、已经过去的保留，历史不丢。
  int archiveSeries(String seriesId, {DateTime? now}) {
    final DateTime stamp = now ?? DateTime.now();
    final PlanSeries? series = _series.findById(seriesId);
    if (series == null) {
      return 0;
    }
    _series.update(series.copyWith(archived: true, updatedAt: stamp));

    int removed = 0;
    for (final PlanEntry plan in _plans.bySeries(seriesId)) {
      if (plan.isDone || plan.at.isBefore(stamp)) {
        continue;
      }
      _plans.delete(plan.id);
      removed++;
    }
    return removed;
  }

  /// 彻底删除系列：规则与所有实例一起删。
  int purgeSeries(String seriesId) {
    final int removed = _plans.deleteSeriesOccurrences(seriesId);
    _series.delete(seriesId);
    return removed;
  }

  /// 恢复被跳过的某一期（撤销删除时用）
  bool restoreOccurrence(PlanSeries series, String occurrenceKey) {
    _series.clearSkipped(series.id, occurrenceKey);
    final DateTime? day = dateFromOccurrenceKey(occurrenceKey);
    if (day == null) {
      return false;
    }
    return _plans.insertIfAbsent(series.buildOccurrence(day));
  }
}
