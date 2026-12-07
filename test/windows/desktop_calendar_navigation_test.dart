import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/plans/presentation/widgets/desktop_plan_calendar.dart';

void main() {
  test('two-week view crosses the year and advances exactly two weeks', () {
    expect(DesktopCalendarView.twoWeeks.range(DateTime(2026, 12, 31)), (
      start: DateTime(2026, 12, 28),
      end: DateTime(2027, 1, 11),
    ));
    expect(
      DesktopCalendarView.twoWeeks.shift(DateTime(2026, 12, 31), 1),
      DateTime(2027, 1, 14),
    );
  });
  test('calendar navigation works across month and year boundaries', () {
    expect(
      DesktopCalendarView.month.shift(DateTime(2026, 1, 31), 1),
      DateTime(2026, 2, 28),
    );
    expect(
      DesktopCalendarView.year.shift(DateTime(2024, 2, 29), 1),
      DateTime(2025, 2, 28),
    );
    expect(DesktopCalendarView.week.range(DateTime(2027, 1, 3)), (
      start: DateTime(2026, 12, 28),
      end: DateTime(2027, 1, 4),
    ));
    expect(DesktopCalendarView.month.range(DateTime(2026, 12, 3)), (
      start: DateTime(2026, 11, 30),
      end: DateTime(2027, 1, 11),
    ));
    expect(DesktopCalendarView.threeDays.range(DateTime(2026, 12, 30)), (
      start: DateTime(2026, 12, 30),
      end: DateTime(2027, 1, 2),
    ));
    expect(
      DesktopCalendarView.agenda.shift(DateTime(2026, 12, 30), 1),
      DateTime(2027, 1, 29),
    );
  });
}
