import 'package:material_ui/material_ui.dart';

/// 重复频率。
enum RecurrenceFreq {
  /// 每 N 天
  daily('daily'),

  /// 每 N 周的指定星期
  weekly('weekly'),

  /// 每 N 月的指定日期
  monthly('monthly');

  const RecurrenceFreq(this.storageValue);

  final String storageValue;

  static RecurrenceFreq? fromStorage(String? value) {
    for (final RecurrenceFreq freq in RecurrenceFreq.values) {
      if (freq.storageValue == value) {
        return freq;
      }
    }
    return null;
  }
}

/// 一条重复规则。
///
/// 只描述「什么时候出现」，不关心标题、备注、提醒——那些属于系列。
/// 这个类刻意做成纯函数集合：给一个锚点日期和一段窗口，就能算出所有
/// 应该出现的日期，方便对闰年、月末夹取这类边界写测试。
///
/// 关键约定：
/// - **槽位键（occurrence key）就是日期本身**（`yyyy-MM-dd`）。移动某一期
///   只改它的实际时刻，不改槽位键，因此原日期不会再生成一次；
/// - **每月 29/30/31 日遇短月夹到最后一天**：1 月 31 日的月度计划在 2 月
///   落在 2 月 28（闰年 29）日，3 月仍然回到 31 日，不会一路漂移；
/// - **`until` 是「含当天」的结束日期**，只比较日期，不比较时刻。
@immutable
class RecurrenceRule {
  const RecurrenceRule({
    required this.freq,
    this.step = 1,
    this.weekdays = const <int>{},
    this.monthDay,
    this.until,
  });

  /// 每天 / 每隔 N 天
  factory RecurrenceRule.daily({int step = 1, DateTime? until}) {
    return RecurrenceRule(
      freq: RecurrenceFreq.daily,
      step: step < 1 ? 1 : step,
      until: until,
    );
  }

  /// 每周 / 每隔 N 周的指定星期（ISO：1 = 周一 … 7 = 周日）
  factory RecurrenceRule.weekly({
    int step = 1,
    required Set<int> weekdays,
    DateTime? until,
  }) {
    return RecurrenceRule(
      freq: RecurrenceFreq.weekly,
      step: step < 1 ? 1 : step,
      weekdays: Set<int>.unmodifiable(weekdays.where(
        (int day) => day >= 1 && day <= 7,
      )),
      until: until,
    );
  }

  /// 每月 / 每隔 N 月的指定日期
  factory RecurrenceRule.monthly({
    int step = 1,
    int? monthDay,
    DateTime? until,
  }) {
    return RecurrenceRule(
      freq: RecurrenceFreq.monthly,
      step: step < 1 ? 1 : step,
      monthDay: monthDay,
      until: until,
    );
  }

  final RecurrenceFreq freq;

  /// 间隔，最小 1
  final int step;

  /// 周重复时选中的星期（ISO 1..7），其它频率为空
  final Set<int> weekdays;

  /// 月重复时的日期（1..31）；为空表示沿用锚点日期的「日」
  final int? monthDay;

  /// 结束日期（含当天）；为空表示长期重复
  final DateTime? until;

  bool get isEndless => until == null;

  RecurrenceRule copyWith({
    RecurrenceFreq? freq,
    int? step,
    Set<int>? weekdays,
    Object? monthDay = _unset,
    Object? until = _unset,
  }) {
    return RecurrenceRule(
      freq: freq ?? this.freq,
      step: step ?? this.step,
      weekdays: weekdays ?? this.weekdays,
      monthDay: identical(monthDay, _unset) ? this.monthDay : monthDay as int?,
      until: identical(until, _unset) ? this.until : until as DateTime?,
    );
  }

  static const Object _unset = Object();

  // ---------------------------------------------------------------------------
  // 计算
  // ---------------------------------------------------------------------------

  /// [day] 是不是这个系列的一个槽位。
  ///
  /// [anchor] 是系列的首期日期（只取年月日）。早于锚点的日期一律不是。
  bool matches(DateTime anchor, DateTime day) {
    final DateTime from = DateUtils.dateOnly(anchor);
    final DateTime target = DateUtils.dateOnly(day);
    final int dayDelta = target.difference(from).inDays;
    if (dayDelta < 0) {
      return false;
    }
    final DateTime? end = until;
    if (end != null && target.isAfter(DateUtils.dateOnly(end))) {
      return false;
    }

    switch (freq) {
      case RecurrenceFreq.daily:
        return dayDelta % step == 0;

      case RecurrenceFreq.weekly:
        final Set<int> days = weekdays.isEmpty
            ? <int>{from.weekday}
            : weekdays;
        if (!days.contains(target.weekday)) {
          return false;
        }
        // 用「所在周的周一」算周差，避免周日 / 周一跨周算错。
        final int weeks = _weekStart(target)
            .difference(_weekStart(from))
            .inDays ~/
            7;
        return weeks >= 0 && weeks % step == 0;

      case RecurrenceFreq.monthly:
        final int months =
            (target.year - from.year) * 12 + (target.month - from.month);
        if (months < 0 || months % step != 0) {
          return false;
        }
        return target.day == dayInMonth(from, target.year, target.month);
    }
  }

  /// [year]/[month] 这个月里，本规则落在第几天。
  ///
  /// 短月夹取逻辑就在这里：31 日的规则遇到 2 月返回 28 或 29。
  int dayInMonth(DateTime anchor, int year, int month) {
    final int wanted = monthDay ?? anchor.day;
    final int last = DateTime(year, month + 1, 0).day;
    if (wanted > last) {
      return last;
    }
    if (wanted < 1) {
      return 1;
    }
    return wanted;
  }

  /// 窗口 [from, to]（含两端）内所有槽位日期，按时间升序。
  ///
  /// 逐日判断而不是「按频率跳步」：窗口通常只有一两个月，逐日最多几十次
  /// 比较，换来的是月末、闰年、跨月规则全都不用单独处理。
  List<DateTime> occurrencesBetween(
    DateTime anchor,
    DateTime from,
    DateTime to,
  ) {
    final DateTime start = DateUtils.dateOnly(from);
    final DateTime end = DateUtils.dateOnly(to);
    if (end.isBefore(start)) {
      return const <DateTime>[];
    }
    final List<DateTime> result = <DateTime>[];
    DateTime cursor = start;
    // 上限兜底：即使调用方传了十年窗口，也不会把主线程算死。
    int guard = 0;
    while (!cursor.isAfter(end) && guard < 4000) {
      if (matches(anchor, cursor)) {
        result.add(cursor);
      }
      cursor = cursor.add(const Duration(days: 1));
      guard++;
    }
    return result;
  }

  /// [after] 之后（不含当天）的第一个槽位；找不到返回 null。
  ///
  /// 用来排下一次提醒，避免每次把整个窗口都算一遍。
  DateTime? nextOccurrenceAfter(DateTime anchor, DateTime after) {
    final DateTime start = DateUtils.dateOnly(after).add(const Duration(days: 1));
    final DateTime? limit = until;
    final DateTime end = limit == null
        ? start.add(const Duration(days: 366 * 2))
        : DateUtils.dateOnly(limit);
    final List<DateTime> found = occurrencesBetween(anchor, start, end);
    return found.isEmpty ? null : found.first;
  }

  static DateTime _weekStart(DateTime day) {
    final DateTime date = DateUtils.dateOnly(day);
    return date.subtract(Duration(days: date.weekday - DateTime.monday));
  }

  // ---------------------------------------------------------------------------
  // 序列化
  // ---------------------------------------------------------------------------

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'freq': freq.storageValue,
      'step': step,
      'weekdays': (weekdays.toList()..sort()).join(','),
      'monthDay': monthDay,
      'until': until?.toIso8601String(),
    };
  }

  static RecurrenceRule? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final RecurrenceFreq? freq = RecurrenceFreq.fromStorage(json['freq'] as String?);
    if (freq == null) {
      return null;
    }
    final Object? rawWeekdays = json['weekdays'];
    final Set<int> weekdays = <int>{};
    if (rawWeekdays is String && rawWeekdays.isNotEmpty) {
      for (final String part in rawWeekdays.split(',')) {
        final int? day = int.tryParse(part.trim());
        if (day != null && day >= 1 && day <= 7) {
          weekdays.add(day);
        }
      }
    }
    final Object? rawUntil = json['until'];
    final DateTime? until =
        rawUntil is String ? DateTime.tryParse(rawUntil) : null;
    return RecurrenceRule(
      freq: freq,
      step: _positiveInt(json['step'], 1),
      weekdays: Set<int>.unmodifiable(weekdays),
      monthDay: _monthDay(json['monthDay']),
      until: until,
    );
  }

  static int _positiveInt(Object? value, int fallback) {
    if (value is int && value >= 1) {
      return value;
    }
    if (value is num && value >= 1) {
      return value.toInt();
    }
    return fallback;
  }

  static int? _monthDay(Object? value) {
    if (value is int && value >= 1 && value <= 31) {
      return value;
    }
    if (value is num && value >= 1 && value <= 31) {
      return value.toInt();
    }
    return null;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is RecurrenceRule &&
        other.freq == freq &&
        other.step == step &&
        other.monthDay == monthDay &&
        other.until == until &&
        other.weekdays.length == weekdays.length &&
        other.weekdays.containsAll(weekdays);
  }

  @override
  int get hashCode {
    final List<int> days = weekdays.toList()..sort();
    return Object.hash(freq, step, monthDay, until, Object.hashAll(days));
  }
}

/// 槽位键：`yyyy-MM-dd`。同一天在同系列里只会出现一次。
String occurrenceKeyOf(DateTime day) {
  final String month = day.month.toString().padLeft(2, '0');
  final String date = day.day.toString().padLeft(2, '0');
  return '${day.year}-$month-$date';
}

/// 从槽位键解析日期；非法返回 null。
DateTime? dateFromOccurrenceKey(String key) {
  final List<String> parts = key.split('-');
  if (parts.length != 3) {
    return null;
  }
  final int? year = int.tryParse(parts[0]);
  final int? month = int.tryParse(parts[1]);
  final int? day = int.tryParse(parts[2]);
  if (year == null || month == null || day == null) {
    return null;
  }
  if (month < 1 || month > 12 || day < 1 || day > 31) {
    return null;
  }
  final DateTime parsed = DateTime(year, month, day);
  if (parsed.month != month || parsed.day != day) {
    return null;
  }
  return parsed;
}
