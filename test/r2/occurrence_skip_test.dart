import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/plans/r2/recurrence/recurrence_engine.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';

void main() {
  test(
    'R46 skip persists as an exclusion and never as abandoned work',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'r2-skip-fixture-',
      );
      final path = '${directory.path}/isolated.db';
      var db = await FocusFlowDatabase.open(path: path);
      addTearDown(() async {
        await db.close();
        await directory.delete(recursive: true);
      });
      final at = DateTime(2026, 12, 4, 9);
      AppState appFor(SqlitePlanRepository repo) => AppState.withRepositories(
        taskRepository: InMemoryTaskRepository(),
        noteRepository: InMemoryNoteRepository(),
        planRepository: repo,
        now: at,
      );
      final repo = await SqlitePlanRepository.load(db);
      final app = appFor(repo);
      addTearDown(app.dispose);
      const id = 'r46-fixed-series';
      final created = await app.createPlanCommitted(
        id: id,
        title: 'Repeat fixture',
        at: at,
        schedule: PlanSchedule.daily,
        recurrence: RecurrenceRule(
          frequency: RecurrenceFrequency.daily,
          count: 3,
        ),
        reminderMinutes: 20,
      );
      expect(created, isNotNull);
      final first = PlanEntry.occurrenceId(id, at);
      final second = PlanEntry.occurrenceId(id, DateTime(2026, 12, 5));
      final end = DateTime(2026, 12, 7);
      expect(app.plansBetween(at, end), hasLength(3));
      final noticeStart = DateTime(2026, 12, 4, 8);
      expect(app.planNoticesDueBetween(noticeStart, at), isNotEmpty);
      expect(await app.skipPlanOccurrence(first), isTrue);
      expect(await app.skipPlanOccurrence(first), isTrue);
      expect(await app.skipPlanOccurrence(id), isFalse);
      expect(app.planById(first), isNull);
      expect(app.planCount, 0);
      expect(app.todayPlanCount, 0);
      expect(app.pendingPlannerItems(at), isEmpty);
      expect(
        app.searchablePlanRecords.map((p) => p.id),
        isNot(contains(first)),
      );
      expect(app.planNoticesDueBetween(noticeStart, at), isEmpty);
      expect(app.plansBetween(at, end).map((p) => p.id), hasLength(2));
      expect(app.planById(second)?.status, PlanStatus.pending);

      final entry = repo.findById(first)!;
      expect(entry.status, PlanStatus.pending);
      expect(entry.suppressed, isFalse);
      expect(entry.skipped, isTrue);
      expect(PlanEntry.fromJson(entry.toJson()), entry);

      await db.close();
      db = await FocusFlowDatabase.open(path: path);
      final reopenedRepo = await SqlitePlanRepository.load(db);
      final reopened = appFor(reopenedRepo);
      addTearDown(reopened.dispose);
      expect(reopenedRepo.findById(first)?.skipped, isTrue);
      expect(reopened.planById(first), isNull);
      expect(reopened.todayPlanCount, 0);
      expect(reopened.plansBetween(at, end), hasLength(2));
      expect(await reopened.skipPlanOccurrence(first), isTrue);
      expect(await reopened.restoreSkippedPlanOccurrence(first), isTrue);
      expect(reopened.planById(first)?.status, PlanStatus.pending);
      expect(reopened.planCount, 1);
      expect(reopened.planNoticesDueBetween(noticeStart, at), isNotEmpty);
    },
  );
}
