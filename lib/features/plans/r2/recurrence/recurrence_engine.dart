import 'dart:convert';

/// Local civil-date recurrence. This module performs no writes or scheduling.
enum RecurrenceFrequency {
  daily,
  workdays,
  weekly,
  monthly,
  yearly,
  afterCompletion,
}

enum MonthlyPattern { day, lastDay, nthWeekday }

enum RecurrenceIssue { invalidField, invalidEnd, firstDateMismatch }

class RecurrenceRule {
  RecurrenceRule({
    required this.frequency,
    this.interval = 1,
    Set<int> weekdays = const {},
    this.monthlyPattern = MonthlyPattern.day,
    this.dayOfMonth,
    this.nth,
    this.weekday,
    this.monthOfYear,
    this.until,
    this.count,
  }) : weekdays = Set<int>.unmodifiable(weekdays);

  final RecurrenceFrequency frequency;
  final int interval;

  /// ISO weekday values (Monday = 1); empty weekly set uses the anchor's weekday.
  final Set<int> weekdays;
  final MonthlyPattern monthlyPattern;
  final int? dayOfMonth;

  /// 1–5 or -1 (last) for [MonthlyPattern.nthWeekday].
  final int? nth;
  final int? weekday;
  final int? monthOfYear;

  /// Inclusive local date (not an instant).
  final DateTime? until;

  /// Counts actual occurrences, including the anchor.
  final int? count;

  String encode() => jsonEncode({
    'frequency': frequency.name,
    'interval': interval,
    'weekdays': weekdays.toList()..sort(),
    'pattern': monthlyPattern.name,
    'day': dayOfMonth,
    'nth': nth,
    'weekday': weekday,
    'month': monthOfYear,
    'until': until == null
        ? null
        : '${until!.year.toString().padLeft(4, '0')}-${until!.month.toString().padLeft(2, '0')}-${until!.day.toString().padLeft(2, '0')}',
    'count': count,
  });

  static RecurrenceRule decode(String encoded) {
    final data = jsonDecode(encoded) as Map<String, dynamic>;
    return RecurrenceRule(
      frequency: RecurrenceFrequency.values.byName(data['frequency'] as String),
      interval: data['interval'] as int,
      weekdays: (data['weekdays'] as List).cast<int>().toSet(),
      monthlyPattern: MonthlyPattern.values.byName(data['pattern'] as String),
      dayOfMonth: data['day'] as int?,
      nth: data['nth'] as int?,
      weekday: data['weekday'] as int?,
      monthOfYear: data['month'] as int?,
      until: data['until'] == null
          ? null
          : DateTime.parse(data['until'] as String),
      count: data['count'] as int?,
    );
  }
}

class RecurrenceOccurrence {
  const RecurrenceOccurrence(this.originalDay, this.scheduledAt, this.ordinal);
  final DateTime originalDay;
  final DateTime scheduledAt;
  final int ordinal;

  /// Completion chains use sequence identity because early/late completion can
  /// yield two original days with the same civil date; dates stay descriptive.
  String get completionKey => 'chain-$ordinal';

  /// Civil key stable across reschedule, DST and UTC offsets. Namespace by series ID.
  String get originalKey =>
      '${originalDay.year.toString().padLeft(4, '0')}-'
      '${originalDay.month.toString().padLeft(2, '0')}-'
      '${originalDay.day.toString().padLeft(2, '0')}';
}

abstract final class RecurrenceEngine {
  /// Use bounded supported civil years; arithmetic does not depend on DST length.
  static const minYear = 1;
  static const maxYear = 9999;

  static DateTime civil(DateTime value) {
    final d = value.toLocal();
    return DateTime.utc(d.year, d.month, d.day);
  }

  static DateTime withClock(DateTime civilDate, DateTime clock) {
    final c = clock.toLocal();
    return DateTime(
      civilDate.year,
      civilDate.month,
      civilDate.day,
      c.hour,
      c.minute,
      c.second,
      c.millisecond,
      c.microsecond,
    );
  }

  static DateTime localDate(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static bool _supported(DateTime value) =>
      value.year >= minYear && value.year <= maxYear;

  static RecurrenceIssue? validate(RecurrenceRule rule, DateTime anchor) {
    final day = civil(anchor);
    if (!_supported(day) ||
        rule.interval < 1 ||
        rule.weekdays.any((d) => d < 1 || d > 7)) {
      return RecurrenceIssue.invalidField;
    }
    if (rule.count != null && (rule.count! < 1 || rule.until != null) ||
        rule.until != null &&
            (!_supported(civil(rule.until!)) ||
                civil(rule.until!).isBefore(day))) {
      return RecurrenceIssue.invalidEnd;
    }
    switch (rule.frequency) {
      case RecurrenceFrequency.daily:
        return null;
      case RecurrenceFrequency.afterCompletion:
        return rule.weekdays.isNotEmpty ||
                rule.monthlyPattern != MonthlyPattern.day ||
                rule.dayOfMonth != null ||
                rule.nth != null ||
                rule.weekday != null ||
                rule.monthOfYear != null
            ? RecurrenceIssue.invalidField
            : null;
      case RecurrenceFrequency.workdays:
        return day.weekday > DateTime.friday
            ? RecurrenceIssue.firstDateMismatch
            : null;
      case RecurrenceFrequency.weekly:
        return rule.weekdays.isNotEmpty && !rule.weekdays.contains(day.weekday)
            ? RecurrenceIssue.firstDateMismatch
            : null;
      case RecurrenceFrequency.monthly:
        if (rule.monthlyPattern == MonthlyPattern.day &&
                !_validDay(rule.dayOfMonth ?? day.day) ||
            rule.monthlyPattern == MonthlyPattern.nthWeekday &&
                (rule.nth == null ||
                    rule.weekday == null ||
                    (rule.nth != -1 && (rule.nth! < 1 || rule.nth! > 5)) ||
                    rule.weekday! < 1 ||
                    rule.weekday! > 7)) {
          return RecurrenceIssue.invalidField;
        }
        return _monthly(rule, day, day.year, day.month) == day
            ? null
            : RecurrenceIssue.firstDateMismatch;
      case RecurrenceFrequency.yearly:
        final month = rule.monthOfYear ?? day.month;
        final date = rule.dayOfMonth ?? day.day;
        if (month < 1 ||
            month > 12 ||
            !_validDay(date) ||
            date > _daysInMonth(2000, month)) {
          return RecurrenceIssue.invalidField;
        }
        return month == day.month && date == day.day
            ? null
            : RecurrenceIssue.firstDateMismatch;
    }
  }

  static bool _validDay(int d) => d >= 1 && d <= 31;

  static int _daysInMonth(int y, int m) => DateTime.utc(y, m + 1, 0).day;

  static DateTime? _monthly(RecurrenceRule r, DateTime anchor, int y, int m) {
    final last = _daysInMonth(y, m);
    final int date;
    switch (r.monthlyPattern) {
      case MonthlyPattern.day:
        date = r.dayOfMonth ?? anchor.day;
      case MonthlyPattern.lastDay:
        date = last;
      case MonthlyPattern.nthWeekday:
        if (r.nth == -1) {
          final weekday = DateTime.utc(y, m, last).weekday;
          date = last - (weekday - r.weekday!) % 7;
        } else {
          final weekday = DateTime.utc(y, m, 1).weekday;
          date = 1 + (r.weekday! - weekday) % 7 + 7 * (r.nth! - 1);
        }
    }
    return date <= last ? DateTime.utc(y, m, date) : null;
  }

  static void _assertValid(RecurrenceRule rule, DateTime anchor) {
    final issue = validate(rule, anchor);
    if (issue != null) throw ArgumentError.value(rule, 'rule', issue.name);
  }

  /// Inclusive start/exclusive end in local civil dates; results are chronological.
  /// A completion-date chain returns only the anchor here; use its own engine
  /// to generate successors from committed outcomes.
  static Iterable<RecurrenceOccurrence> between(
    RecurrenceRule rule,
    DateTime anchor, {
    required DateTime start,
    required DateTime end,
  }) sync* {
    _assertValid(rule, anchor);
    final lower = civil(start);
    final upper = civil(end);
    if (!upper.isAfter(lower)) return;
    for (final occurrence in _generate(rule, anchor, upper, lower: lower)) {
      final civilDay = DateTime.utc(
        occurrence.originalDay.year,
        occurrence.originalDay.month,
        occurrence.originalDay.day,
      );
      if (!civilDay.isBefore(lower)) yield occurrence;
    }
  }

  static List<RecurrenceOccurrence> preview(
    RecurrenceRule rule,
    DateTime anchor, {
    int limit = 3,
  }) {
    _assertValid(rule, anchor);
    if (limit < 0) throw ArgumentError.value(limit, 'limit');
    return List.unmodifiable(
      _generate(rule, anchor, DateTime.utc(maxYear + 1)).take(limit),
    );
  }

  /// Valid inclusive starting choices, not projected occurrences. The
  /// interval is measured from whichever candidate is chosen by the user;
  /// using it to filter the choices would wrongly skip valid sparse anchors.
  static List<DateTime> candidateStarts(
    RecurrenceRule rule,
    DateTime proposed, {
    int take = 3,
  }) {
    if (take <= 0) return const [];
    final issue = validate(rule, proposed);
    if (issue != null && issue != RecurrenceIssue.firstDateMismatch) {
      return const [];
    }
    final start = civil(proposed);
    final end = rule.until == null
        ? DateTime.utc(maxYear + 1)
        : civil(rule.until!).add(const Duration(days: 1));
    final shape = RecurrenceRule(
      frequency: rule.frequency == RecurrenceFrequency.afterCompletion
          ? RecurrenceFrequency.daily
          : rule.frequency,
      weekdays: rule.weekdays,
      monthlyPattern: rule.monthlyPattern,
      dayOfMonth: rule.dayOfMonth,
      nth: rule.nth,
      weekday: rule.weekday,
      monthOfYear: rule.monthOfYear,
    );
    // Workday projection normally assumes a valid anchor. Drive this search
    // day-by-day only for workdays instead (a bounded tiny constant per result).
    final choices = shape.frequency == RecurrenceFrequency.workdays
        ? _candidateWorkdays(start, end)
        : _dates(shape, start, end);
    return List<DateTime>.unmodifiable(
      choices
          .where((day) => !day.isBefore(start))
          .map((day) => withClock(day, proposed))
          .where((day) => validate(rule, day) == null)
          .take(take),
    );
  }

  static Iterable<DateTime> _candidateWorkdays(
    DateTime day,
    DateTime end,
  ) sync* {
    for (
      var current = day;
      current.isBefore(end);
      current = current.add(const Duration(days: 1))
    ) {
      if (current.weekday <= DateTime.friday) yield current;
    }
  }

  static Iterable<RecurrenceOccurrence> _generate(
    RecurrenceRule r,
    DateTime anchor,
    DateTime exclusive, {
    DateTime? lower,
  }) sync* {
    final first = civil(anchor);
    final until = r.until == null ? null : civil(r.until!);
    final limit = until != null && until.isBefore(exclusive)
        ? until.add(const Duration(days: 1))
        : exclusive;
    final upper = limit.year > maxYear ? DateTime.utc(maxYear + 1) : limit;
    if (r.frequency == RecurrenceFrequency.daily && lower != null) {
      final span = upper.difference(first).inDays;
      final delta = lower.difference(first).inDays;
      var step = delta <= 0 ? 0 : 1 + (delta - 1) ~/ r.interval;
      // Check the period bound before multiplication (interval is caller data).
      final maxStep = span > 0 ? (span - 1) ~/ r.interval : -1;
      while (step <= maxStep && step < (r.count ?? step + 1)) {
        final day = first.add(Duration(days: step * r.interval));
        yield RecurrenceOccurrence(
          localDate(day),
          withClock(day, anchor),
          ++step,
        );
      }
      return;
    }
    var ordinal = 0;
    for (final day in _dates(r, first, upper)) {
      if (day.isBefore(first)) continue;
      ordinal++;
      yield RecurrenceOccurrence(
        localDate(day),
        withClock(day, anchor),
        ordinal,
      );
      if (r.count == ordinal) break;
    }
  }

  static Iterable<DateTime> _dates(
    RecurrenceRule r,
    DateTime first,
    DateTime end,
  ) sync* {
    if (!first.isBefore(end)) return;
    final span = end.difference(first).inDays;
    switch (r.frequency) {
      case RecurrenceFrequency.afterCompletion:
        yield first;
      case RecurrenceFrequency.daily:
        for (var offset = 0; offset < span; offset += r.interval) {
          yield first.add(Duration(days: offset));
        }
      case RecurrenceFrequency.workdays:
        for (var offset = 0; ; offset += r.interval) {
          // Each full five-workday cycle advances by one civil week.
          if (offset >= span) break;
          final days =
              offset ~/ 5 * 7 +
              offset % 5 +
              (first.weekday - 1 + offset % 5 >= 5 ? 2 : 0);
          if (days >= span) break;
          yield first.add(Duration(days: days));
        }
      case RecurrenceFrequency.weekly:
        final monday = first.subtract(Duration(days: first.weekday - 1));
        final days =
            (r.weekdays.isEmpty ? {first.weekday} : r.weekdays).toList()
              ..sort();
        final weeks = (end.difference(monday).inDays + 6) ~/ 7;
        for (var week = 0; week < weeks; week += r.interval) {
          for (final weekday in days) {
            final candidate = monday.add(
              Duration(days: week * 7 + weekday - 1),
            );
            if (candidate.isBefore(end)) yield candidate;
          }
        }
      case RecurrenceFrequency.monthly:
        final months = (end.year - first.year) * 12 + end.month - first.month;
        for (var offset = 0; offset <= months; offset += r.interval) {
          final period = DateTime.utc(first.year, first.month + offset);
          final candidate = _monthly(r, first, period.year, period.month);
          if (candidate != null && candidate.isBefore(end)) yield candidate;
        }
      case RecurrenceFrequency.yearly:
        final month = r.monthOfYear ?? first.month;
        final day = r.dayOfMonth ?? first.day;
        final years = end.year - first.year;
        for (var offset = 0; offset <= years; offset += r.interval) {
          final year = first.year + offset;
          if (day > _daysInMonth(year, month)) continue;
          final candidate = DateTime.utc(year, month, day);
          if (candidate.isBefore(end)) yield candidate;
        }
    }
  }
}
