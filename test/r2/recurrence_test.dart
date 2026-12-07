import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/plans/r2/recurrence/completion_recurrence.dart';
import 'package:focus_flow/features/plans/r2/recurrence/recurrence_engine.dart';

List<String> keys(Iterable<RecurrenceOccurrence> occurrences) =>
    occurrences.map((x) => x.originalKey).toList();

void main() {
  test(
    'weekly multiday is Monday-anchored, skips off weeks and respects count',
    () {
      final rule = RecurrenceRule(
        frequency: RecurrenceFrequency.weekly,
        interval: 2,
        weekdays: {DateTime.friday, DateTime.monday},
        count: 4,
      );
      final anchor = DateTime(2026, 12, 25, 9, 15);
      expect(keys(RecurrenceEngine.preview(rule, anchor, limit: 9)), [
        '2026-12-25',
        '2027-01-04',
        '2027-01-08',
        '2027-01-18',
      ]);
      final later = RecurrenceEngine.between(
        rule,
        anchor,
        start: DateTime(2027, 1, 8),
        end: DateTime(2027, 1, 18),
      ).single;
      expect(later.ordinal, 3);
      expect(later.scheduledAt, DateTime(2027, 1, 8, 9, 15));
    },
  );

  test('daily, workdays and exclusive query end vs inclusive rule end', () {
    final friday = DateTime(2026, 12, 25);
    final rule = RecurrenceRule(
      frequency: RecurrenceFrequency.workdays,
      until: DateTime(2026, 12, 29),
    );
    expect(keys(RecurrenceEngine.preview(rule, friday, limit: 9)), [
      '2026-12-25',
      '2026-12-28',
      '2026-12-29',
    ]);
    expect(
      keys(
        RecurrenceEngine.preview(
          RecurrenceRule(frequency: RecurrenceFrequency.workdays, interval: 3),
          DateTime(2026, 12, 24),
        ),
      ),
      ['2026-12-24', '2026-12-29', '2027-01-01'],
    );
    final daily = RecurrenceRule(
      frequency: RecurrenceFrequency.daily,
      interval: 2,
    );
    expect(
      keys(
        RecurrenceEngine.between(
          daily,
          friday,
          start: DateTime(2026, 12, 26),
          end: DateTime(2026, 12, 29),
        ),
      ),
      ['2026-12-27'],
    );
  });

  test(
    'invalid first dates and contradictory or impossible rules are explicit',
    () {
      final friday = DateTime(2026, 12, 25);
      expect(
        RecurrenceEngine.validate(
          RecurrenceRule(frequency: RecurrenceFrequency.weekly, weekdays: {1}),
          friday,
        ),
        RecurrenceIssue.firstDateMismatch,
      );
      expect(
        RecurrenceEngine.validate(
          RecurrenceRule(
            frequency: RecurrenceFrequency.daily,
            until: friday,
            count: 1,
          ),
          friday,
        ),
        RecurrenceIssue.invalidEnd,
      );
      expect(
        RecurrenceEngine.validate(
          RecurrenceRule(
            frequency: RecurrenceFrequency.yearly,
            monthOfYear: 2,
            dayOfMonth: 30,
          ),
          friday,
        ),
        RecurrenceIssue.invalidField,
      );
      expect(
        () => RecurrenceEngine.preview(
          RecurrenceRule(frequency: RecurrenceFrequency.daily, interval: 0),
          friday,
        ),
        throwsArgumentError,
      );
    },
  );

  test(
    'monthly 31, true month-end, and fifth or last weekday are distinct',
    () {
      final lastJanuary = DateTime(2027, 1, 31);
      final fixed31 = RecurrenceRule(
        frequency: RecurrenceFrequency.monthly,
        dayOfMonth: 31,
        count: 3,
      );
      expect(keys(RecurrenceEngine.preview(fixed31, lastJanuary, limit: 9)), [
        '2027-01-31',
        '2027-03-31',
        '2027-05-31',
      ]);
      final monthEnd = RecurrenceRule(
        frequency: RecurrenceFrequency.monthly,
        monthlyPattern: MonthlyPattern.lastDay,
      );
      expect(keys(RecurrenceEngine.preview(monthEnd, lastJanuary)), [
        '2027-01-31',
        '2027-02-28',
        '2027-03-31',
      ]);
      final fifthSunday = RecurrenceRule(
        frequency: RecurrenceFrequency.monthly,
        monthlyPattern: MonthlyPattern.nthWeekday,
        nth: 5,
        weekday: 7,
      );
      expect(keys(RecurrenceEngine.preview(fifthSunday, lastJanuary)), [
        '2027-01-31',
        '2027-05-30',
        '2027-08-29',
      ]);
      final lastSunday = RecurrenceRule(
        frequency: RecurrenceFrequency.monthly,
        monthlyPattern: MonthlyPattern.nthWeekday,
        nth: -1,
        weekday: 7,
      );
      expect(keys(RecurrenceEngine.preview(lastSunday, lastJanuary)), [
        '2027-01-31',
        '2027-02-28',
        '2027-03-28',
      ]);
    },
  );

  test(
    'yearly leap day skips missing years (including 2100), uses actual count',
    () {
      final leap = RecurrenceRule(
        frequency: RecurrenceFrequency.yearly,
        monthOfYear: 2,
        dayOfMonth: 29,
        count: 3,
      );
      expect(
        keys(RecurrenceEngine.preview(leap, DateTime(2096, 2, 29), limit: 9)),
        ['2096-02-29', '2104-02-29', '2108-02-29'],
      );
    },
  );

  test(
    'completion chain bases next date on actual completion or original skip',
    () {
      final rule = RecurrenceRule(
        frequency: RecurrenceFrequency.afterCompletion,
        interval: 3,
        count: 2,
      );
      final anchor = DateTime(2026, 12, 30, 9, 15);
      final current = RecurrenceEngine.preview(rule, anchor).single;
      CompletionDecision decide(
        CompletionAction action, {
        DateTime? at,
        DateTime? abandonNextDay,
        bool abandonStops = false,
        SuccessorState successor = SuccessorState.none,
      }) => CompletionRecurrence.decide(
        rule: rule,
        anchor: anchor,
        current: current,
        action: action,
        completedAt: at,
        abandonNextDay: abandonNextDay,
        abandonStops: abandonStops,
        successorState: successor,
      );
      expect(
        decide(
          CompletionAction.complete,
          at: DateTime(2026, 12, 29),
        ).successor?.scheduledAt,
        DateTime(2027, 1, 1, 9, 15),
      );
      final next = decide(
        CompletionAction.complete,
        at: DateTime(2027, 1, 1),
      ).successor!;
      expect(next.originalKey, '2027-01-04');
      final sameDay = decide(
        CompletionAction.complete,
        at: DateTime(2026, 12, 27),
      ).successor!;
      expect(sameDay.originalKey, current.originalKey);
      expect(sameDay.completionKey, isNot(current.completionKey));
      expect(
        decide(CompletionAction.skip).successor?.originalKey,
        '2027-01-02',
      );
      expect(
        decide(CompletionAction.abandon).effect,
        CompletionEffect.requiresAbandonChoice,
      );
      expect(
        decide(CompletionAction.abandon, abandonStops: true).effect,
        CompletionEffect.stop,
      );
      expect(
        decide(
          CompletionAction.abandon,
          abandonNextDay: DateTime(2027, 1, 8),
        ).successor?.originalKey,
        '2027-01-08',
      );
      expect(decide(CompletionAction.restore).effect, CompletionEffect.restore);
      expect(
        decide(
          CompletionAction.restore,
          successor: SuccessorState.untouched,
        ).effect,
        CompletionEffect.restoreAndWithdraw,
      );
      expect(
        decide(
          CompletionAction.restore,
          successor: SuccessorState.recorded,
        ).effect,
        CompletionEffect.historyConflict,
      );
      expect(
        CompletionRecurrence.decide(
          rule: rule,
          anchor: anchor,
          current: next,
          action: CompletionAction.skip,
        ).effect,
        CompletionEffect.end,
      );
    },
  );

  test('completion cadence cannot combine with fixed-calendar filters', () {
    final friday = DateTime(2026, 12, 25);
    expect(
      RecurrenceEngine.validate(
        RecurrenceRule(
          frequency: RecurrenceFrequency.afterCompletion,
          weekdays: {5},
        ),
        friday,
      ),
      RecurrenceIssue.invalidField,
    );
  });

  test('daily bounded far-future query preserves ordinals and count', () {
    final anchor = DateTime(1, 1, 1, 9);
    final start = DateTime(9998, 12, 31);
    final ordinal =
        DateTime.utc(9998, 12, 31).difference(DateTime.utc(1, 1, 1)).inDays + 1;
    final rule = RecurrenceRule(
      frequency: RecurrenceFrequency.daily,
      count: ordinal,
    );
    final matches = RecurrenceEngine.between(
      rule,
      anchor,
      start: start,
      end: DateTime(9999, 1, 2),
    ).toList();
    expect(matches.single.originalKey, '9998-12-31');
    expect(matches.single.ordinal, ordinal);
  });
}
