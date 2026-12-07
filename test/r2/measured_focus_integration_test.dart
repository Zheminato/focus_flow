import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:focus_flow/data/backup/backup_format.dart';
import 'package:focus_flow/data/database/database_schema.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/sqlite_focus_session_repository.dart';
import 'package:focus_flow/data/sync/sync_snapshot.dart';
import 'package:focus_flow/features/statistics/domain/focus_stats.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/data/timer_state_store.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/features/timer/domain/timer_session_result.dart';
import 'package:focus_flow/features/timer/r2/focus_activity_ledger.dart';
import 'package:focus_flow/shared/models/focus_session.dart';
import 'package:focus_flow/shared/models/plan_focus_link.dart';

import '../support/fake_clock.dart';

FocusSession session({
  required String id,
  required DateTime start,
  required DateTime end,
  required int seconds,
  List<FocusActivityInterval>? intervals,
}) => FocusSession(
  id: id,
  taskTitleSnapshot: 'Synthetic integration record',
  mode: TimerMode.stopwatch,
  startedAt: start,
  endedAt: end,
  actualFocusSeconds: seconds,
  targetSeconds: 0,
  completionReason: FocusEndReason.earlyStop,
  createdAt: end,
  focusIntervals: intervals,
  planLink: const PlanFocusLink(
    planId: 'synthetic-plan',
    titleSnapshot: 'Synthetic plan',
  ),
);

void main() {
  setUpAll(sqfliteFfiInit);
  test(
    'cross-midnight pause survives restart and preserves work placement',
    () async {
      final start = DateTime(2026, 12, 4, 23, 59, 39, 123);
      final clock = FakeClock(start);
      final store = InMemoryTimerStateStore();
      final before = TimerController(clock: clock, store: store);
      before.start();
      clock.advance(const Duration(seconds: 40));
      before.pause();
      await before.flush();
      before.dispose();

      clock.jumpTo(DateTime(2026, 12, 5, 6, 0, 5, 123));
      final after = TimerController(clock: clock, store: store);
      addTearDown(after.dispose);
      await after.restore();
      after.resume();
      clock.advance(const Duration(seconds: 22));
      final recorded = <TimerSessionResult>[];
      after.onSessionFinished = recorded.add;
      final pausedBackup = after.exportPausedSnapshot();
      expect(pausedBackup?['focusIntervals'], hasLength(2));
      after.finish();
      expect(recorded, hasLength(1));
      final result = recorded.single;
      expect(result.seconds, 62);
      final intervals = result.focusIntervals!;
      expect(intervals.map((span) => span.duration.inSeconds), [40, 22]);
      final work = session(
        id: 'measured',
        start: start,
        end: intervals.last.end,
        seconds: result.seconds,
        intervals: intervals,
      );
      final stats = FocusStats(sessions: [work], today: DateTime(2026, 12, 5));
      final days = work.splitByDay();
      expect(days, {DateTime(2026, 12, 4): 20, DateTime(2026, 12, 5): 42});
      final periods = {
        for (final item in stats.monthPeriods(start)) item.period: item.seconds,
      };
      expect(periods, {
        DayPeriod.dawn: 20,
        DayPeriod.morning: 22,
        DayPeriod.afternoon: 0,
        DayPeriod.evening: 20,
      });
      expect(stats.monthSeconds(start), 62);
      expect(stats.hasLegacyIntervalEstimates, isFalse);
    },
  );

  test(
    'synthetic v4 remains readable; v5 persists measured and unknown records',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'focusflow-v4-synthetic-',
      );
      addTearDown(() => folder.delete(recursive: true));
      final path = folder.path + Platform.pathSeparator + 'fixture.sqlite';
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 4,
          onCreate: (db, _) async {
            for (final sql in kSchemaStatements) {
              await db.execute(
                sql.replaceFirst('activity_intervals TEXT,', ''),
              );
            }
          },
        ),
      );
      final start = DateTime(2026, 12, 4, 23, 58);
      final end = start.add(const Duration(seconds: 90));
      await old.insert('focus_sessions', {
        'id': 'synthetic-v4',
        'task_title_snapshot': 'Old record',
        'timer_mode': TimerMode.stopwatch.storageValue,
        'started_at': start.millisecondsSinceEpoch,
        'ended_at': end.millisecondsSinceEpoch,
        'actual_focus_seconds': 90,
        'target_seconds': 0,
        'created_at': end.millisecondsSinceEpoch,
      });
      await old.close();

      final db = await FocusFlowDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      addTearDown(db.close);
      expect(await db.db.getVersion(), 5);
      await FocusFlowDatabase.ensureSchema(db.db);
      final repo = await SqliteFocusSessionRepository.load(db);
      final preserved = repo.readAll().single;
      expect(preserved.id, 'synthetic-v4');
      expect(preserved.actualFocusSeconds, 90);
      expect(preserved.focusIntervals, isNull);
      expect(
        FocusStats(
          sessions: [preserved],
          today: start,
        ).hasLegacyIntervalEstimates,
        isTrue,
      );
      final measured = session(
        id: 'synthetic-v5',
        start: start,
        end: end,
        seconds: 60,
        intervals: [
          FocusActivityInterval(start, start.add(const Duration(minutes: 1))),
        ],
      );
      repo.insert(measured);
      await repo.flush();
      await repo.reload();
      final row = repo.readAll().firstWhere((s) => s.id == measured.id);
      expect(
        row.focusIntervals!.map((span) => span.toJson()),
        measured.focusIntervals!.map((span) => span.toJson()),
      );
      expect(row.planLink?.planId, 'synthetic-plan');
      expect(await db.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);

      final document = BackupDocument(
        formatVersion: BackupCodec.r2FormatVersion,
        schemaVersion: kDatabaseVersion,
        appVersion: 'synthetic',
        exportedAt: end,
        tasks: const [],
        plans: const [],
        notes: const [],
        groups: const [],
        sessions: [measured, preserved],
      );
      final reopened = BackupCodec.decode(
        BackupCodec.encode(document),
        allowR2: true,
      );
      expect(reopened.sessions.first.focusIntervals, hasLength(1));
      expect(reopened.sessions.last.focusIntervals, isNull);
      expect(reopened.sessions.first.planLink?.planId, 'synthetic-plan');
      final snapshot = SyncSnapshot(
        deviceId: 'synthetic',
        deviceName: 'test',
        sequence: 1,
        exportedAt: end,
        wireVersion: 2,
        entities: [
          SyncEntity(
            kind: 'sessions',
            id: row.id,
            rev: 1,
            updatedAt: end,
            deleted: false,
            origin: 'test',
            payload: row.toJson(),
          ),
        ],
      );
      final decoded = SyncSnapshot.decode(
        snapshot.encode(),
        expectedWireVersion: 2,
      );
      expect(
        FocusSession.fromJson(decoded.entities.single.payload)?.focusIntervals,
        hasLength(1),
      );
    },
  );

  test('each grouping dimension independently reconciles the real total', () {
    final start = DateTime(2026, 12, 4, 9);
    FocusSession sample(
      String id,
      int second,
      String title,
      String taskId,
      String? planId,
      String planTitle,
    ) {
      final a = start.add(Duration(seconds: second));
      final b = a.add(const Duration(seconds: 60));
      return FocusSession(
        id: id,
        taskId: taskId,
        taskTitleSnapshot: title,
        mode: TimerMode.stopwatch,
        startedAt: a,
        endedAt: b,
        createdAt: b,
        actualFocusSeconds: 60,
        targetSeconds: 0,
        completionReason: FocusEndReason.earlyStop,
        planLink: planId == null
            ? null
            : PlanFocusLink(planId: planId, titleSnapshot: planTitle),
        focusIntervals: [FocusActivityInterval(a, b)],
      );
    }

    final stats = FocusStats(
      sessions: [
        sample('first', 0, '旧计时名', 'clock-a', 'plan-a', '旧计划名'),
        sample('renamed', 60, '新计时名', 'clock-a', 'plan-a', '新计划名'),
        sample('free', 120, '别的计时', 'clock-b', null, ''),
      ],
      today: start,
    );
    final timer = stats.slicesOn(start);
    expect(timer.map((it) => it.title), ['新计时名', '别的计时']);
    expect(timer.map((it) => it.seconds), [120, 60]);
    final plan = stats.slicesOn(start, dimension: FocusSliceDimension.plan);
    expect(plan.map((it) => it.title), ['新计划名', '未关联计划']);
    expect(plan.map((it) => it.seconds), [120, 60]);
    expect(stats.todaySeconds, 180);
  });
}
