import 'package:material_ui/material_ui.dart';

import '../../../shared/models/focus_session.dart';

/// 一天里的四个专注时段。
///
/// 划分方式固定为 6 小时一段，跨时段、跨午夜、跨月的会话按**实际重叠秒数**
/// 拆分（见 [FocusStats.monthPeriods]），不做四舍五入的「归到开始时段」。
enum DayPeriod {
  dawn('00:00-06:00'),
  morning('06:00-12:00'),
  afternoon('12:00-18:00'),
  evening('18:00-24:00');

  const DayPeriod(this.range);

  /// 展示用的时间范围（纯数字，两套文案共用）
  final String range;

  /// 时段起始小时
  int get startHour => index * 6;
}

/// A session contributes to exactly one slice in either dimension.
enum FocusSliceDimension { timerTask, plan }

/// 今日饼图里的一块：某个计时项/计划当天累计的专注时长。
@immutable
class FocusSlice {
  const FocusSlice({
    required this.title,
    required this.seconds,
    required this.ratio,
    this.isOther = false,
  });

  /// 计时项名称（来自历史记录的 `task_title_snapshot`）
  final String title;

  /// 当天累计有效专注秒数
  final int seconds;

  /// 占当天总时长的比例（0~1）
  final double ratio;

  /// 是否是「其他」聚合块
  final bool isOther;

  int get minutes => (seconds / 60).round();
}

/// 本月某个时段的专注汇总。
@immutable
class PeriodFocus {
  const PeriodFocus({
    required this.period,
    required this.seconds,
    required this.ratio,
  });

  final DayPeriod period;

  final int seconds;

  /// 占本月总时长的比例（0~1）
  final double ratio;

  int get minutes => (seconds / 60).round();
}

/// 统计取数的唯一入口。
///
/// 统计页面只跟这个类打交道：把「一堆专注记录」变成「今天多少、这周多少、
/// 这个月每天多少」，页面本身不做任何日期运算，也不持有任何演示数据。
///
/// 口径约定（全应用统一）：
/// - **时长**按秒累加，展示时才换算成分钟；跨午夜的记录按实际时间段拆到两天；
/// - **次数**以「一次结算的专注会话」为单位，记在会话开始那天；
///   番茄钟的每个工作阶段各算一次，休息不算；
/// - 日均 = 总时长 / 有记录的天数（没有记录就不参与平均，避免被空白天数稀释）。
@immutable
class FocusStats {
  FocusStats({required List<FocusSession> sessions, required DateTime today})
    : _sessions = List<FocusSession>.unmodifiable(
        List<FocusSession>.of(sessions)..sort(
          (FocusSession a, FocusSession b) =>
              b.startedAt.compareTo(a.startedAt),
        ),
      ),
      today = DateUtils.dateOnly(today);

  /// 统计基准日（只保留年月日）
  final DateTime today;

  final List<FocusSession> _sessions;

  /// 全部记录，按开始时间倒序
  List<FocusSession> get sessions => _sessions;

  /// 是否有任何记录
  bool get isEmpty => _sessions.isEmpty;

  /// Date and time-of-day placements from old totals cannot be fully exact.
  bool get hasLegacyIntervalEstimates =>
      _sessions.any((session) => session.focusIntervals == null);

  // ---------------------------------------------------------------------------
  // 累计
  // ---------------------------------------------------------------------------

  /// 累计有效专注次数（每次结算的会话 / 番茄钟工作阶段算一次）
  int get totalCount => _sessions.length;

  /// 累计专注秒数
  int get totalSeconds => _sessions.fold<int>(
    0,
    (int sum, FocusSession s) => sum + s.actualFocusSeconds,
  );

  /// 有记录的天数
  int get activeDayCount => _secondsByDay.length;

  /// 日均专注秒数：只按有记录的天数平均
  int get averageDailySeconds {
    final int days = activeDayCount;
    if (days == 0) {
      return 0;
    }
    return (totalSeconds / days).round();
  }

  /// 连续专注天数。
  ///
  /// 今天有记录就从今天往前数；今天还没开始，就从昨天往前数
  /// （不能因为「今天还没练」就把昨天的连续记录清零）。
  int get streakDays {
    DateTime cursor = today;
    if (secondsOn(cursor) == 0) {
      cursor = cursor.subtract(const Duration(days: 1));
      if (secondsOn(cursor) == 0) {
        return 0;
      }
    }
    int count = 0;
    while (!cursor.isBefore(earliestDay) && secondsOn(cursor) > 0) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  // ---------------------------------------------------------------------------
  // 当日
  // ---------------------------------------------------------------------------

  int get todaySeconds => secondsOn(today);

  int get todayCount => countOn(today);

  // ---------------------------------------------------------------------------
  // 明细查询
  // ---------------------------------------------------------------------------

  /// 某一天的专注秒数
  int secondsOn(DateTime day) => _secondsByDay[DateUtils.dateOnly(day)] ?? 0;

  /// 某一天的专注次数（按会话开始时间归属）
  int countOn(DateTime day) {
    final DateTime target = DateUtils.dateOnly(day);
    return _sessions
        .where((FocusSession s) => DateUtils.isSameDay(s.startedAt, target))
        .length;
  }

  /// 某一天的记录明细，按开始时间倒序
  List<FocusSession> sessionsOn(DateTime day) {
    final DateTime target = DateUtils.dateOnly(day);
    return List<FocusSession>.unmodifiable(
      _sessions.where(
        (FocusSession s) => DateUtils.isSameDay(s.startedAt, target),
      ),
    );
  }

  /// 一段日期区间的总秒数（含首尾两天）
  int secondsBetween(DateTime from, DateTime to) {
    int total = 0;
    DateTime cursor = DateUtils.dateOnly(from);
    final DateTime last = DateUtils.dateOnly(to);
    while (!cursor.isAfter(last)) {
      total += secondsOn(cursor);
      cursor = cursor.add(const Duration(days: 1));
    }
    return total;
  }

  /// 一段日期区间内每天的分布（含首尾两天，没有数据的天补 0）
  List<DailyFocus> dailyRange(DateTime from, DateTime to) {
    final List<DailyFocus> result = <DailyFocus>[];
    DateTime cursor = DateUtils.dateOnly(from);
    final DateTime last = DateUtils.dateOnly(to);
    while (!cursor.isAfter(last)) {
      result.add(DailyFocus(day: cursor, seconds: secondsOn(cursor)));
      cursor = cursor.add(const Duration(days: 1));
    }
    return List<DailyFocus>.unmodifiable(result);
  }

  /// 最近 [days] 天（最后一项是今天）
  List<DailyFocus> recentDays(int days) {
    final int span = days < 1 ? 1 : days;
    return dailyRange(today.subtract(Duration(days: span - 1)), today);
  }

  /// 某个月的每日分布（整月，没有数据的天补 0）
  List<DailyFocus> monthDays(DateTime month) {
    final DateTime first = DateTime(month.year, month.month);
    final DateTime last = DateTime(month.year, month.month + 1, 0);
    return dailyRange(first, last);
  }

  /// 某个月的专注秒数
  int monthSeconds(DateTime month) {
    final DateTime first = DateTime(month.year, month.month);
    final DateTime last = DateTime(month.year, month.month + 1, 0);
    return secondsBetween(first, last);
  }

  /// 某个月有记录的天数
  int monthActiveDays(DateTime month) {
    return monthDays(month).where((DailyFocus d) => d.seconds > 0).length;
  }

  /// 某个月的专注次数
  ///
  /// 按会话开始时间归月，和 [countOn] 同一口径：同一天做两次算两次，
  /// 跨月的那一次只算在开始的月份里。
  int monthCount(DateTime month) {
    final DateTime first = DateTime(month.year, month.month);
    final DateTime next = DateTime(month.year, month.month + 1);
    return _sessions
        .where(
          (FocusSession s) =>
              !s.startedAt.isBefore(first) && s.startedAt.isBefore(next),
        )
        .length;
  }

  /// 某一年的每月分布（12 项，没有数据的月补 0）
  List<MonthlyFocus> yearMonths(int year) {
    return List<MonthlyFocus>.unmodifiable(
      List<MonthlyFocus>.generate(12, (int index) {
        final DateTime month = DateTime(year, index + 1);
        return MonthlyFocus(month: month, seconds: monthSeconds(month));
      }),
    );
  }

  /// 某一年的总秒数
  int yearSeconds(int year) {
    return yearMonths(year)
        .fold<int>(0, (int sum, MonthlyFocus item) => sum + item.seconds);
  }

  // ---------------------------------------------------------------------------
  // 今日专注分布（饼图）
  // ---------------------------------------------------------------------------

  /// 今天按计时项分组的专注时长，按从多到少排列。
  ///
  /// 口径：
  /// - 只统计今天实际发生的有效专注秒数（跨午夜按实际时间段拆，和
  ///   [secondsOn] 用的是同一张按天汇总表，两边不会互相矛盾）；
  /// - 有 ID 的计时项/计划按稳定 ID 分组，使用最近的标题快照；
  ///   旧版无计时项 ID 时，沿用标题作为兼容分组。
  /// - 超过 [maxNamed] 项时，其余合并成一块「其他」，总时长保持准确；
  /// - 没有记录时返回空列表（由界面决定不画空饼图）。
  List<FocusSlice> slicesOn(
    DateTime day, {
    int maxNamed = 5,
    String otherLabel = '其他',
    String unlinkedPlanLabel = '未关联计划',
    FocusSliceDimension dimension = FocusSliceDimension.timerTask,
  }) {
    final DateTime target = DateUtils.dateOnly(day);
    final int total = secondsOn(target);
    if (total <= 0) {
      return const <FocusSlice>[];
    }

    final Map<String, int> byId = <String, int>{};
    final Map<String, String> labels = <String, String>{};
    for (final FocusSession session in _sessions) {
      final int share = session.splitByDay()[target] ?? 0;
      if (share <= 0) {
        continue;
      }
      final plan = session.planLink;
      final taskTitle = session.taskTitleSnapshot.trim();
      final String key;
      final String label;
      switch (dimension) {
        case FocusSliceDimension.timerTask:
          key = session.taskId == null || session.focusIntervals == null
              ? 'title:' + taskTitle
              : 'task:' + session.taskId!;
          label = taskTitle.isEmpty ? otherLabel : taskTitle;
        case FocusSliceDimension.plan:
          key = plan == null ? 'unlinked' : 'plan:' + plan.planId;
          label = plan?.titleSnapshot ?? unlinkedPlanLabel;
      }
      labels.putIfAbsent(key, () => label);
      byId.update(key, (int value) => value + share, ifAbsent: () => share);
    }
    if (byId.isEmpty) {
      return const <FocusSlice>[];
    }

    final List<MapEntry<String, int>> sorted = byId.entries.toList()
      ..sort((MapEntry<String, int> a, MapEntry<String, int> b) {
        final int bySeconds = b.value.compareTo(a.value);
        if (bySeconds != 0) return bySeconds;
        final byName = labels[a.key]!.compareTo(labels[b.key]!);
        return byName == 0 ? a.key.compareTo(b.key) : byName;
      });

    final List<FocusSlice> result = <FocusSlice>[];
    final int named = sorted.length <= maxNamed ? sorted.length : maxNamed;
    int namedSeconds = 0;
    for (int i = 0; i < named; i++) {
      namedSeconds += sorted[i].value;
      result.add(
        FocusSlice(
          title: labels[sorted[i].key]!,
          seconds: sorted[i].value,
          ratio: sorted[i].value / total,
        ),
      );
    }
    if (named < sorted.length) {
      final int rest = total - namedSeconds;
      // 极短的其他项可能四舍五入成 0 秒：仍然保留，总时长必须对得上
      result.add(
        FocusSlice(
          title: otherLabel,
          seconds: rest,
          ratio: rest / total,
          isOther: true,
        ),
      );
    }
    return List<FocusSlice>.unmodifiable(result);
  }

  /// 今天按计时项分组的专注时长
  List<FocusSlice> get todaySlices => slicesOn(today);

  // ---------------------------------------------------------------------------
  // 本月专注时段分布
  // ---------------------------------------------------------------------------

  /// 本月四个时段各自的专注时长。
  ///
  /// 计算方式：
  /// 1. 先用 [FocusSession.splitByDay] 把每条会话拆到具体日期（跨午夜、跨月
  ///    都在这里处理，只保留落在本月的部分）；
  /// 2. 再把每一天分到的那部分秒数，按该会话在这一天内的**实际时间重叠**
  ///    拆成四段；
  /// 3. 因而四个时段之和恒等于 [monthSeconds]，不会和月度卡片对不上。
  List<PeriodFocus> monthPeriods(DateTime month) {
    final DateTime first = DateTime(month.year, month.month);
    final DateTime next = DateTime(month.year, month.month + 1);
    final Map<DayPeriod, int> totals = <DayPeriod, int>{
      for (final DayPeriod period in DayPeriod.values) period: 0,
    };

    for (final FocusSession session in _sessions) {
      if (!session.endedAt.isAfter(first) ||
          !session.startedAt.isBefore(next)) {
        continue;
      }
      session.splitByDay().forEach((DateTime day, int seconds) {
        if (seconds <= 0 || day.isBefore(first) || !day.isBefore(next)) {
          return;
        }
        _splitDayIntoPeriods(session, day, seconds).forEach((
          DayPeriod period,
          int value,
        ) {
          totals[period] = totals[period]! + value;
        });
      });
    }

    final int total = totals.values.fold<int>(0, (int a, int b) => a + b);
    return List<PeriodFocus>.unmodifiable(
      List<PeriodFocus>.generate(DayPeriod.values.length, (int index) {
        final DayPeriod period = DayPeriod.values[index];
        final int seconds = totals[period]!;
        return PeriodFocus(
          period: period,
          seconds: seconds,
          ratio: total == 0 ? 0 : seconds / total,
        );
      }),
    );
  }

  /// 某个月某个时段的秒数
  int periodSeconds(DateTime month, DayPeriod period) {
    for (final PeriodFocus item in monthPeriods(month)) {
      if (item.period == period) {
        return item.seconds;
      }
    }
    return 0;
  }

  /// 把「某天分到的 [daySeconds] 秒」按真实时间重叠拆到四个时段。
  ///
  /// 最后一段取余数，保证同一天四个时段相加严格等于 [daySeconds]。
  static Map<DayPeriod, int> _splitDayIntoPeriods(
    FocusSession session,
    DateTime day,
    int daySeconds,
  ) {
    final DateTime dayStart = DateUtils.dateOnly(day);
    final DateTime dayEnd = DateTime(day.year, day.month, day.day + 1);
    final measured = session.focusIntervals;
    if (measured != null) {
      return {
        for (final period in DayPeriod.values)
          period: measured.fold<int>(0, (total, span) {
            final start = DateTime(
              day.year,
              day.month,
              day.day,
              period.startHour,
            );
            final end = period == DayPeriod.evening
                ? dayEnd
                : DateTime(day.year, day.month, day.day, period.startHour + 6);
            return total + span.secondsInside(start, end);
          }),
      };
    }
    final DateTime start = session.startedAt.isBefore(dayStart)
        ? dayStart
        : session.startedAt;
    final DateTime end = session.endedAt.isAfter(dayEnd)
        ? dayEnd
        : session.endedAt;
    final int span = end.difference(start).inSeconds;

    // 时间戳异常或长度为零：整段归到开始时刻所在时段
    if (span <= 0) {
      return <DayPeriod, int>{_periodOf(session.startedAt): daySeconds};
    }

    final List<(DayPeriod, int)> segments = <(DayPeriod, int)>[];
    for (final DayPeriod period in DayPeriod.values) {
      final DateTime periodStart = dayStart.add(
        Duration(hours: period.startHour),
      );
      final DateTime periodEnd = period == DayPeriod.evening
          ? dayEnd
          : periodStart.add(const Duration(hours: 6));
      final DateTime overlapStart = start.isAfter(periodStart)
          ? start
          : periodStart;
      final DateTime overlapEnd = end.isBefore(periodEnd) ? end : periodEnd;
      if (overlapEnd.isAfter(overlapStart)) {
        segments.add((period, overlapEnd.difference(overlapStart).inSeconds));
      }
    }
    if (segments.isEmpty) {
      return <DayPeriod, int>{_periodOf(start): daySeconds};
    }

    final Map<DayPeriod, int> result = <DayPeriod, int>{};
    int assigned = 0;
    for (int i = 0; i < segments.length; i++) {
      final (DayPeriod period, int seconds) = segments[i];
      final int share = i == segments.length - 1
          ? daySeconds - assigned
          : (daySeconds * seconds / span).round();
      final int safe = share < 0 ? 0 : share;
      result[period] = (result[period] ?? 0) + safe;
      assigned += safe;
    }
    return result;
  }

  static DayPeriod _periodOf(DateTime time) {
    return DayPeriod.values[(time.hour ~/ 6).clamp(0, 3)];
  }

  /// 记录里出现过的最早日期（没有记录时返回今天）
  DateTime get earliestDay {
    if (_sessions.isEmpty) {
      return today;
    }
    DateTime earliest = today;
    for (final FocusSession session in _sessions) {
      if (session.startedAt.isBefore(earliest)) {
        earliest = session.startedAt;
      }
    }
    return DateUtils.dateOnly(earliest);
  }

  // ---------------------------------------------------------------------------
  // 内部：按天汇总一次，之后所有查询都走这张表
  // ---------------------------------------------------------------------------

  late final Map<DateTime, int> _secondsByDay = _buildSecondsByDay();

  Map<DateTime, int> _buildSecondsByDay() {
    final Map<DateTime, int> result = <DateTime, int>{};
    for (final FocusSession session in _sessions) {
      session.splitByDay().forEach((DateTime day, int seconds) {
        result.update(
          day,
          (int value) => value + seconds,
          ifAbsent: () => seconds,
        );
      });
    }
    return result;
  }
}
