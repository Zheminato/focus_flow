import 'recurrence_engine.dart';

enum CompletionAction { complete, skip, abandon, stop, restore }

enum CompletionEffect {
  generate,
  end,
  stop,
  restore,
  restoreAndWithdraw,
  requiresAbandonChoice,
  historyConflict,
  invalid,
}

enum SuccessorState { none, untouched, recorded }

/// A pure decision to be committed by a caller in one transaction.
/// [historyConflict] never implies deletion: callers must ask for a resolution
/// that retains the existing history and preserves at most one active chain.
class CompletionDecision {
  const CompletionDecision(this.effect, {this.successor});
  final CompletionEffect effect;
  final RecurrenceOccurrence? successor;
}

abstract final class CompletionRecurrence {
  static CompletionDecision decide({
    required RecurrenceRule rule,
    required DateTime anchor,
    required RecurrenceOccurrence current,
    required CompletionAction action,
    DateTime? completedAt,
    DateTime? abandonNextDay,
    bool abandonStops = false,
    SuccessorState successorState = SuccessorState.none,
  }) {
    if (rule.frequency != RecurrenceFrequency.afterCompletion ||
        RecurrenceEngine.validate(rule, anchor) != null ||
        current.ordinal < 1 ||
        current.ordinal > (rule.count ?? current.ordinal) ||
        (abandonStops && abandonNextDay != null)) {
      return const CompletionDecision(CompletionEffect.invalid);
    }
    if (action == CompletionAction.restore) {
      return CompletionDecision(switch (successorState) {
        SuccessorState.none => CompletionEffect.restore,
        SuccessorState.untouched => CompletionEffect.restoreAndWithdraw,
        SuccessorState.recorded => CompletionEffect.historyConflict,
      });
    }
    if (action == CompletionAction.stop ||
        (action == CompletionAction.abandon && abandonStops)) {
      return const CompletionDecision(CompletionEffect.stop);
    }
    if (successorState != SuccessorState.none) {
      return const CompletionDecision(CompletionEffect.historyConflict);
    }
    if (current.ordinal == rule.count) {
      return const CompletionDecision(CompletionEffect.end);
    }
    final original = DateTime.utc(
      current.originalDay.year,
      current.originalDay.month,
      current.originalDay.day,
    );
    final DateTime nextDay;
    switch (action) {
      case CompletionAction.complete:
        if (completedAt == null) {
          return const CompletionDecision(CompletionEffect.invalid);
        }
        final actual = RecurrenceEngine.civil(completedAt);
        // Clamp arithmetic before constructing an out-of-range date.
        if (_outside(actual, rule.interval)) {
          return const CompletionDecision(CompletionEffect.end);
        }
        nextDay = actual.add(Duration(days: rule.interval));
      case CompletionAction.skip:
        if (_outside(original, rule.interval)) {
          return const CompletionDecision(CompletionEffect.end);
        }
        nextDay = original.add(Duration(days: rule.interval));
      case CompletionAction.abandon:
        if (abandonNextDay == null) {
          return const CompletionDecision(
            CompletionEffect.requiresAbandonChoice,
          );
        }
        nextDay = RecurrenceEngine.civil(abandonNextDay);
      default:
        return const CompletionDecision(CompletionEffect.invalid);
    }
    if (nextDay.year < RecurrenceEngine.minYear) {
      return const CompletionDecision(CompletionEffect.invalid);
    }
    if (rule.until != null &&
            nextDay.isAfter(RecurrenceEngine.civil(rule.until!)) ||
        nextDay.year > RecurrenceEngine.maxYear) {
      return const CompletionDecision(CompletionEffect.end);
    }
    return CompletionDecision(
      CompletionEffect.generate,
      successor: RecurrenceOccurrence(
        RecurrenceEngine.localDate(nextDay),
        RecurrenceEngine.withClock(nextDay, anchor),
        current.ordinal + 1,
      ),
    );
  }

  static bool _outside(DateTime day, int offset) =>
      offset >=
      DateTime.utc(RecurrenceEngine.maxYear + 1).difference(day).inDays;
}
