import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/plans/r2/recurrence/recurrence_engine.dart';

void main() {
  test(
    'candidate anchors are computed through the civil rule, not 30 days',
    () {
      final proposed = DateTime(2026, 12, 4, 21, 30);
      final monthlyLast = RecurrenceRule(
        frequency: RecurrenceFrequency.monthly,
        monthlyPattern: MonthlyPattern.lastDay,
        interval: 7,
        count: 1,
      );
      expect(RecurrenceEngine.candidateStarts(monthlyLast, proposed), [
        DateTime(2026, 12, 31, 21, 30),
        DateTime(2027, 1, 31, 21, 30),
        DateTime(2027, 2, 28, 21, 30),
      ]);
      final leap = RecurrenceRule(
        frequency: RecurrenceFrequency.yearly,
        monthOfYear: 2,
        dayOfMonth: 29,
        until: DateTime(2104, 2, 29),
      );
      expect(RecurrenceEngine.candidateStarts(leap, DateTime(2098, 3, 1, 9)), [
        DateTime(2104, 2, 29, 9),
      ]);
    },
  );

  test('weekend and weekday candidates retain the proposed local clock', () {
    final saturday = DateTime(2026, 12, 5, 11, 45);
    final rule = RecurrenceRule(frequency: RecurrenceFrequency.workdays);
    expect(RecurrenceEngine.candidateStarts(rule, saturday), [
      DateTime(2026, 12, 7, 11, 45),
      DateTime(2026, 12, 8, 11, 45),
      DateTime(2026, 12, 9, 11, 45),
    ]);
    final weekly = RecurrenceRule(
      frequency: RecurrenceFrequency.weekly,
      weekdays: {DateTime.tuesday, DateTime.thursday},
      until: DateTime(2026, 12, 8),
    );
    expect(RecurrenceEngine.candidateStarts(weekly, saturday), [
      DateTime(2026, 12, 8, 11, 45),
    ]);
  });
}
