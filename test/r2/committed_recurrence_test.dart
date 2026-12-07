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
    'committed fixed repeat survives reopening and keeps occurrence edits',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'r2-repeat-store-',
      );
      final db = await FocusFlowDatabase.open(
        path: '${directory.path}/test.db',
      );
      addTearDown(() async {
        await db.close();
        await directory.delete(recursive: true);
      });
      final first = DateTime(2026, 12, 2, 9);
      AppState openState(SqlitePlanRepository repo) =>
          AppState.withRepositories(
            taskRepository: InMemoryTaskRepository(),
            noteRepository: InMemoryNoteRepository(),
            planRepository: repo,
            now: first,
          );
      final state = openState(await SqlitePlanRepository.load(db));
      addTearDown(state.dispose);
      final rule = RecurrenceRule(
        frequency: RecurrenceFrequency.weekly,
        weekdays: {DateTime.wednesday, DateTime.friday},
        count: 3,
      );
      final plan = await state.createPlanCommitted(
        id: 'weekly',
        title: 'Study',
        at: first,
        schedule: PlanSchedule.daily,
        recurrence: rule,
        reminderMinutes: 20,
        deadline: DateTime(2026, 12, 3, 17),
        deadlineHasTime: true,
      );
      expect(plan, isNotNull);
      expect(
        await state.createPlanCommitted(
          id: 'invalid',
          title: 'Wrong anchor',
          at: DateTime(2026, 12, 3, 9),
          schedule: PlanSchedule.daily,
          recurrence: rule,
        ),
        isNull,
      );
      final reopenedRepo = await SqlitePlanRepository.load(db);
      final reopened = openState(reopenedRepo);
      addTearDown(reopened.dispose);
      final range = reopened.plansBetween(first, DateTime(2027, 1));
      expect(range.map((p) => p.at), [
        first,
        DateTime(2026, 12, 4, 9),
        DateTime(2026, 12, 9, 9),
      ]);
      expect(range.map((p) => p.reminderMinutes), [20, 20, 20]);
      expect(
        reopened.planById(
          PlanEntry.occurrenceId('weekly', DateTime(2026, 12, 3)),
        ),
        isNull,
      );
      expect(
        reopened.planById(
          PlanEntry.occurrenceId('weekly', DateTime(2026, 12, 11)),
        ),
        isNull,
      );
      expect(reopened.completePlan(range[1].id), isTrue);
      expect(reopened.plansOn(DateTime(2026, 12, 4)).single.isDone, isTrue);
      expect(
        reopened
            .pendingPlannerItems(DateTime(2026, 12, 12))
            .where((p) => p.seriesId == 'weekly')
            .map((p) => p.at),
        [DateTime(2026, 12, 9, 9)],
      );
      expect(range.map((p) => p.deadline?.toLocal()), [
        DateTime(2026, 12, 3, 17),
        DateTime(2026, 12, 5, 17),
        DateTime(2026, 12, 10, 17),
      ]);
      expect(
        reopened.reschedulePlan(range[2].id, DateTime(2026, 12, 11)),
        isTrue,
      );
      final moved = reopened.planById(range[2].id)!;
      expect(moved.at, DateTime(2026, 12, 11, 9));
      expect(moved.deadline, DateTime(2026, 12, 10, 17));
      expect(moved.reminderMinutes, 20);
      await reopenedRepo.flush();
      final reloaded = await SqlitePlanRepository.load(db);
      expect(reloaded.findById(range[1].id)?.isDone, isTrue);
    },
    skip: !Platform.isWindows,
  );

  test('repeat-until civil date round trips without time zone conversion', () {
    final until = DateTime(2028, 2, 29);
    final rule = RecurrenceRule(
      frequency: RecurrenceFrequency.monthly,
      monthlyPattern: MonthlyPattern.lastDay,
      until: until,
    );
    final read = RecurrenceRule.decode(rule.encode());
    expect(read.until, until);
    expect(
      RecurrenceEngine.preview(
        read,
        DateTime(2027, 12, 31, 9),
        limit: 5,
      ).map((row) => row.originalKey),
      ['2027-12-31', '2028-01-31', '2028-02-29'],
    );
  });
}
