/// One half-open interval during which focus actually ran.
final class FocusActivityInterval {
  FocusActivityInterval(this.start, this.end) {
    if (!end.isAfter(start)) {
      throw ArgumentError.value(end, 'end', 'Must be after start.');
    }
  }

  final DateTime start;
  final DateTime end;

  Duration get duration => end.difference(start);

  List<int> toJson() => [
    start.millisecondsSinceEpoch,
    end.millisecondsSinceEpoch,
  ];

  /// Decode measured intervals without inventing missing time.
  /// Each observed segment is stored with whole-second duration, which
  /// matches the timer's displayed/settled precision.
  static List<FocusActivityInterval>? decode(
    Object? raw, {
    required int expectedSeconds,
  }) {
    if (raw is! List || raw.length > 10000) return null;
    final result = <FocusActivityInterval>[];
    var total = 0;
    DateTime? lastEnd;
    for (final row in raw) {
      if (row is! List || row.length != 2 || row[0] is! int || row[1] is! int)
        return null;
      final startMs = row[0] as int;
      final endMs = row[1] as int;
      if (startMs <= 0 ||
          endMs > 8640000000000000 ||
          endMs <= startMs ||
          (endMs - startMs) % 1000 != 0)
        return null;
      final start = DateTime.fromMillisecondsSinceEpoch(startMs);
      final end = DateTime.fromMillisecondsSinceEpoch(endMs);
      if (lastEnd != null && start.isBefore(lastEnd)) return null;
      result.add(FocusActivityInterval(start, end));
      lastEnd = end;
      total += (endMs - startMs) ~/ 1000;
      if (total > expectedSeconds) return null;
    }
    return total == expectedSeconds
        ? List<FocusActivityInterval>.unmodifiable(result)
        : null;
  }

  /// Integer attribution uses the same origin on both sides of a boundary.
  /// Adjacent windows therefore conserve whole seconds even at ms offsets.
  int secondsInside(DateTime a, DateTime b) {
    final left = start.isAfter(a) ? start : a;
    final right = end.isBefore(b) ? end : b;
    if (!right.isAfter(left)) return 0;
    return right.difference(start).inSeconds - left.difference(start).inSeconds;
  }
}

/// Immutable measured intervals; legacy records keep their known total only.
final class FocusActivity {
  factory FocusActivity.measured(Iterable<FocusActivityInterval> intervals) {
    final copy = List<FocusActivityInterval>.unmodifiable(intervals);
    var total = Duration.zero;
    DateTime? lastEnd;
    for (final interval in copy) {
      if (lastEnd != null && interval.start.isBefore(lastEnd)) {
        throw ArgumentError('Activity intervals must be ordered and disjoint.');
      }
      total += interval.duration;
      lastEnd = interval.end;
    }
    return FocusActivity._(copy, total);
  }

  factory FocusActivity.legacy(Duration total) {
    if (total.isNegative) throw ArgumentError.value(total, 'total');
    return FocusActivity._(null, total);
  }

  const FocusActivity._(this.intervals, this.total);

  /// Null means the old record did not record intervals, not zero activity.
  final List<FocusActivityInterval>? intervals;
  final Duration total;
}

/// State for a single work phase. Callers supply times; no process clock here.
///
/// Instants must be nondecreasing across transitions, including paused time.
/// A caller encountering wall-clock rollback must select a trustworthy clock
/// policy before retrying, rather than recording a synthetic active interval.
final class FocusActivityLedger {
  factory FocusActivityLedger({Duration? target}) {
    if (target != null && target <= Duration.zero) {
      throw ArgumentError.value(target, 'target', 'Must be positive.');
    }
    return FocusActivityLedger._(
      const [],
      Duration.zero,
      target,
      null,
      null,
      false,
    );
  }

  const FocusActivityLedger._(
    this._intervals,
    this.closedDuration,
    this.target,
    this.activeStart,
    this.observedAt,
    this.isStopped,
  );

  final List<FocusActivityInterval> _intervals;
  final Duration closedDuration;
  final Duration? target;
  final DateTime? activeStart;
  final DateTime? observedAt;
  final bool isStopped;

  bool get isRunning => activeStart != null;

  FocusActivityLedger resume(DateTime at) {
    _validate(at);
    if (isStopped) throw StateError('Stopped focus cannot resume.');
    return FocusActivityLedger._(
      _intervals,
      closedDuration,
      target,
      activeStart ?? at,
      at,
      false,
    );
  }

  FocusActivityLedger pause(DateTime at) => _close(at, stop: false);
  FocusActivityLedger stop(DateTime at) => _close(at, stop: true);

  /// Includes any unfinished active interval, without mutating this ledger.
  FocusActivity snapshot(DateTime at) {
    _validate(at);
    return FocusActivity.measured(_through(at));
  }

  FocusActivityLedger _close(DateTime at, {required bool stop}) {
    _validate(at);
    final interval = _currentInterval(at);
    final total = closedDuration + (interval?.duration ?? Duration.zero);
    final limit = target;
    return FocusActivityLedger._(
      interval == null
          ? _intervals
          : List<FocusActivityInterval>.unmodifiable([..._intervals, interval]),
      total,
      limit,
      null,
      at,
      isStopped || stop || (limit != null && total >= limit),
    );
  }

  Iterable<FocusActivityInterval> _through(DateTime at) sync* {
    yield* _intervals;
    final interval = _currentInterval(at);
    if (interval != null) yield interval;
  }

  FocusActivityInterval? _currentInterval(DateTime at) {
    final start = activeStart;
    if (start == null || !at.isAfter(start)) return null;
    final limit = target;
    final cutoff = limit == null ? at : start.add(limit - closedDuration);
    final end = at.isBefore(cutoff) ? at : cutoff;
    return end.isAfter(start) ? FocusActivityInterval(start, end) : null;
  }

  void _validate(DateTime at) {
    final last = observedAt;
    if (last != null && at.isBefore(last)) {
      throw ArgumentError.value(at, 'at', 'Precedes last observed transition.');
    }
  }
}
