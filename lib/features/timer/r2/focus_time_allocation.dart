import 'focus_activity_ledger.dart';

/// Real instants that delimit one local date and its four civil-day periods.
/// Five boundaries are supplied by the caller's time-zone implementation.
final class FocusCivilDay {
  factory FocusCivilDay(String dateKey, Iterable<DateTime> boundaries) {
    final copy = List<DateTime>.unmodifiable(boundaries);
    if (dateKey.trim().isEmpty || copy.length != 5) {
      throw ArgumentError('Expected a date key and five period boundaries.');
    }
    for (var i = 1; i < copy.length; i++) {
      if (copy[i].isBefore(copy[i - 1])) {
        throw ArgumentError('Civil-day boundaries cannot go backward.');
      }
    }
    if (!copy.last.isAfter(copy.first)) {
      throw ArgumentError('A supplied civil day must have a positive span.');
    }
    return FocusCivilDay._(dateKey, copy);
  }

  const FocusCivilDay._(this.dateKey, this.boundaries);

  final String dateKey;
  final List<DateTime> boundaries;
  DateTime get start => boundaries.first;
  DateTime get end => boundaries.last;
}

typedef FocusPeriodKey = ({String dateKey, int periodIndex});

final class FocusTimeAllocation {
  FocusTimeAllocation._(
    Map<FocusPeriodKey, Duration> byPeriod,
    this.unallocated,
  ) : byPeriod = Map.unmodifiable(byPeriod);

  /// Exact measured activity for supplied periods, keyed by a zero-based index.
  final Map<FocusPeriodKey, Duration> byPeriod;

  /// Includes known legacy total and measured time outside supplied days.
  /// Kept separate so callers cannot mistake it for zero or invent day shares.
  final Duration unallocated;

  Duration onDay(String dateKey) {
    var total = Duration.zero;
    for (final entry in byPeriod.entries) {
      if (entry.key.dateKey == dateKey) total += entry.value;
    }
    return total;
  }
}

/// Splits real intervals using supplied local calendar boundaries, not fixed
/// 24-hour days or fixed six-hour offsets in UTC.
FocusTimeAllocation allocateFocusTime(
  FocusActivity activity,
  Iterable<FocusCivilDay> civilDays,
) {
  final days = List<FocusCivilDay>.of(civilDays)
    ..sort((a, b) => a.start.compareTo(b.start));
  final seenDates = <String>{};
  DateTime? lastEnd;
  for (final day in days) {
    if (!seenDates.add(day.dateKey) ||
        (lastEnd != null && day.start.isBefore(lastEnd))) {
      throw ArgumentError('Civil days must be distinct and disjoint.');
    }
    lastEnd = day.end;
  }
  final intervals = activity.intervals;
  if (intervals == null || intervals.isEmpty || days.isEmpty) {
    return FocusTimeAllocation._({}, activity.total);
  }

  final result = <FocusPeriodKey, Duration>{};
  var assigned = Duration.zero;
  var index = 0;
  for (final day in days) {
    for (var period = 0; period < 4; period++) {
      final start = day.boundaries[period];
      final end = day.boundaries[period + 1];
      if (!end.isAfter(start)) continue;
      while (index < intervals.length && !intervals[index].end.isAfter(start)) {
        index++;
      }
      for (var i = index; i < intervals.length; i++) {
        final interval = intervals[i];
        if (!interval.start.isBefore(end)) break;
        final a = interval.start.isAfter(start) ? interval.start : start;
        final b = interval.end.isBefore(end) ? interval.end : end;
        if (!b.isAfter(a)) continue;
        final overlap = b.difference(a);
        final key = (dateKey: day.dateKey, periodIndex: period);
        result.update(key, (value) => value + overlap, ifAbsent: () => overlap);
        assigned += overlap;
      }
    }
  }

  return FocusTimeAllocation._(result, activity.total - assigned);
}
