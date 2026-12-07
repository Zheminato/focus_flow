import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/timer/r2/focus_activity_ledger.dart';
import 'package:focus_flow/features/timer/r2/focus_time_allocation.dart';

FocusCivilDay utcDay(int day) => FocusCivilDay('2026-12-$day', [
  for (var i = 0; i <= 4; i++) DateTime.utc(2026, 12, day, i * 6),
]);

void main() {
  test('pause across midnight allocates only actual running time', () {
    final start = DateTime.utc(2026, 12, 3, 23, 58);
    final paused = DateTime.utc(2026, 12, 3, 23, 59);
    final resumed = DateTime.utc(2026, 12, 4, 0, 3);
    final end = DateTime.utc(2026, 12, 4, 0, 5);
    final running = FocusActivityLedger().resume(start);
    final stopped = running.pause(paused).resume(resumed).stop(end);
    final result = allocateFocusTime(stopped.snapshot(end), [
      utcDay(4),
      utcDay(3),
    ]);
    expect(stopped.snapshot(end).total, const Duration(minutes: 3));
    expect(result.onDay('2026-12-3'), const Duration(minutes: 1));
    expect(result.onDay('2026-12-4'), const Duration(minutes: 2));
    expect(
      result.byPeriod[(dateKey: '2026-12-3', periodIndex: 3)],
      const Duration(minutes: 1),
    );
    expect(
      result.byPeriod[(dateKey: '2026-12-4', periodIndex: 0)],
      const Duration(minutes: 2),
    );
    expect(result.unallocated, Duration.zero);
    expect(running.isRunning, isTrue);
    expect(stopped.isStopped, isTrue);
  });

  test('countdown caps at the first effective target after a pause', () {
    final start = DateTime.utc(2026, 12, 4, 8);
    final paused = DateTime.utc(2026, 12, 4, 8, 1);
    final resumed = DateTime.utc(2026, 12, 4, 9);
    final late = DateTime.utc(2026, 12, 4, 10);
    final ledger = FocusActivityLedger(target: const Duration(minutes: 3))
        .resume(start)
        .pause(paused)
        .resume(resumed);
    final snapshot = ledger.snapshot(late);
    expect(snapshot.total, const Duration(minutes: 3));
    expect(snapshot.intervals?.last.end, DateTime.utc(2026, 12, 4, 9, 2));
    final settled = ledger.pause(late);
    expect(settled.isStopped, isTrue);
    expect(settled.snapshot(late).total, snapshot.total);
    expect(() => settled.resume(late), throwsStateError);
  });

  test('idle, paused and zero-length events contribute nothing', () {
    final instant = DateTime.utc(2026, 12, 3, 23, 58);
    final hourLater = instant.add(const Duration(hours: 1));
    final empty = FocusActivityLedger()
        .resume(instant)
        .pause(instant)
        .stop(hourLater);
    expect(empty.snapshot(hourLater).intervals, isEmpty);
    expect(empty.snapshot(hourLater).total, Duration.zero);
    expect(
      allocateFocusTime(empty.snapshot(hourLater), [
        utcDay(3),
        utcDay(4),
      ]).byPeriod,
      isEmpty,
    );
    expect(
      () => FocusActivityLedger(target: Duration.zero),
      throwsArgumentError,
    );
  });

  test('clock rollback is refused without changing original ledger', () {
    final start = DateTime.utc(2026, 12, 4, 9, 1);
    final earlier = start.subtract(const Duration(seconds: 30));
    final stopped = FocusActivityLedger().resume(start).pause(start);
    expect(() => stopped.resume(earlier), throwsArgumentError);
    expect(() => stopped.snapshot(earlier), throwsArgumentError);
    expect(() => stopped.stop(earlier), throwsArgumentError);
    expect(stopped.isStopped, isFalse);
    expect(stopped.snapshot(start).total, Duration.zero);
  });

  test('civil buckets honor a 23-hour spring and 25-hour autumn day', () {
    // Injected New York boundaries: 00:00, 06:00, 12:00, 18:00, next 00:00.
    final spring = FocusCivilDay('2026-03-08', [
      DateTime.utc(2026, 3, 8, 5),
      DateTime.utc(2026, 3, 8, 10),
      DateTime.utc(2026, 3, 8, 16),
      DateTime.utc(2026, 3, 8, 22),
      DateTime.utc(2026, 3, 9, 4),
    ]);
    final autumn = FocusCivilDay('2026-11-01', [
      DateTime.utc(2026, 11, 1, 4),
      DateTime.utc(2026, 11, 1, 11),
      DateTime.utc(2026, 11, 1, 17),
      DateTime.utc(2026, 11, 1, 23),
      DateTime.utc(2026, 11, 2, 5),
    ]);
    final result = allocateFocusTime(
      FocusActivity.measured([
        FocusActivityInterval(spring.start, spring.end),
        FocusActivityInterval(autumn.start, autumn.end),
      ]),
      [autumn, spring],
    );
    expect(result.onDay(spring.dateKey), const Duration(hours: 23));
    expect(result.onDay(autumn.dateKey), const Duration(hours: 25));
    expect(
      result.byPeriod[(dateKey: spring.dateKey, periodIndex: 0)],
      const Duration(hours: 5),
    );
    expect(
      result.byPeriod[(dateKey: autumn.dateKey, periodIndex: 0)],
      const Duration(hours: 7),
    );
    expect(result.unallocated, Duration.zero);
  });

  test(
    'legacy and unrequested days retain known totals without invented buckets',
    () {
      final known = const Duration(minutes: 5);
      final legacy = FocusActivity.legacy(known);
      expect(legacy.intervals, isNull);
      final legacyResult = allocateFocusTime(legacy, [utcDay(4)]);
      expect(legacyResult.byPeriod, isEmpty);
      expect(legacyResult.unallocated, known);

      final measured = FocusActivity.measured([
        FocusActivityInterval(
          DateTime.utc(2026, 12, 3, 23, 58),
          DateTime.utc(2026, 12, 4, 0, 3),
        ),
      ]);
      final partial = allocateFocusTime(measured, [utcDay(4)]);
      expect(partial.onDay('2026-12-4'), const Duration(minutes: 3));
      expect(partial.unallocated, const Duration(minutes: 2));
    },
  );

  test(
    'half-open boundary has no double-counting and keeps subsecond sums',
    () {
      final start = DateTime.utc(2026, 12, 4, 6);
      final ledger = FocusActivityLedger()
          .resume(start.subtract(const Duration(milliseconds: 125)))
          .pause(start)
          .resume(start)
          .stop(start.add(const Duration(milliseconds: 375)));
      final result = allocateFocusTime(
        ledger.snapshot(start.add(const Duration(milliseconds: 375))),
        [utcDay(4)],
      );
      expect(
        result.byPeriod[(dateKey: '2026-12-4', periodIndex: 0)],
        const Duration(milliseconds: 125),
      );
      expect(
        result.byPeriod[(dateKey: '2026-12-4', periodIndex: 1)],
        const Duration(milliseconds: 375),
      );
      expect(result.onDay('2026-12-4'), const Duration(milliseconds: 500));
      expect(result.unallocated, Duration.zero);
    },
  );

  test('reject disconnected ordering and duplicate civil-day coverage', () {
    final start = DateTime.utc(2026, 12, 4);
    final end = start.add(const Duration(minutes: 1));
    final interval = FocusActivityInterval(start, end);
    expect(() => FocusActivityInterval(end, start), throwsArgumentError);
    expect(
      () => FocusActivity.measured([interval, interval]),
      throwsArgumentError,
    );
    expect(
      () => allocateFocusTime(FocusActivity.measured([interval]), [
        utcDay(4),
        utcDay(4),
      ]),
      throwsArgumentError,
    );
  });
}
