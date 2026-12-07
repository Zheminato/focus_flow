import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/plans/r2/recurrence/recurrence_engine.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/plan_reminder.dart';

void main() {
  test(
    'fixed revision keeps stable keys and history and switches projections',
    () async {
      final dir = await Directory.systemTemp.createTemp('r2-series-revision-');
      final path = '${dir.path}/isolated.db';
      var db = await FocusFlowDatabase.open(path: path);
      addTearDown(() async {
        await db.close();
        await dir.delete(recursive: true);
      });
      AppState createApp(SqlitePlanRepository repo) =>
          AppState.withRepositories(
            taskRepository: InMemoryTaskRepository(),
            noteRepository: InMemoryNoteRepository(),
            planRepository: repo,
            now: DateTime(2026, 12, 4),
          );
      final repo = await SqlitePlanRepository.load(db);
      final app = createApp(repo);
      addTearDown(app.dispose);
      const seriesId = 'r2-stable-series-revision';
      final series = (await app.createPlanCommitted(
        id: seriesId,
        title: 'old cadence',
        at: DateTime(2026, 12, 4, 9),
        schedule: PlanSchedule.daily,
        recurrence: RecurrenceRule(
          frequency: RecurrenceFrequency.daily,
          count: 9,
        ),
      ))!;
      String key(int day) =>
          PlanEntry.occurrenceId(seriesId, DateTime(2026, 12, day));
      expect(app.completePlan(key(5)), isTrue);
      expect(await app.skipPlanOccurrence(key(8)), isTrue);
      expect(
        app.updatePlan(key(9), title: 'protected explicit exception'),
        isTrue,
      );
      final scopeDraft = app.fixedSeriesDraft(app.planById(key(6))!);
      expect(RecurrenceRule.decode(scopeDraft!.recurrenceSpec!).count, 7);
      final recurrence = RecurrenceRule(
        frequency: RecurrenceFrequency.weekly,
        weekdays: {DateTime.sunday, DateTime.tuesday},
        count: 3,
      );
      Future<bool> revise() => app.saveFixedSeriesRevision(
        expectedSeries: series,
        effectiveFrom: DateTime(2026, 12, 6),
        rule: recurrence,
        at: DateTime(2026, 12, 6, 10),
        title: 'new cadence',
        note: 'new fields',
        deadline: null,
        deadlineHasTime: false,
        reminderRules: [PlanReminder.scheduled(30)],
      );
      expect(await revise(), isTrue);
      expect(
        await revise(),
        isFalse,
        reason: 'must not overwrite a newer revision',
      );
      expect(app.planById(key(4))?.title, 'old cadence');
      expect(app.planById(key(5))?.status, PlanStatus.completed);
      expect(app.planById(key(6))?.at, DateTime(2026, 12, 6, 10));
      expect(app.planById(key(6))?.title, 'new cadence');
      expect(app.planById(key(7)), isNull);
      expect(app.planById(key(8)), isNull);
      expect(app.planById(key(9))?.title, 'protected explicit exception');
      expect(app.planById(key(13))?.title, 'new cadence');
      expect(app.planById(key(15)), isNull);
      expect(
        app.planNoticesDueBetween(
          DateTime(2026, 12, 8, 9, 25),
          DateTime(2026, 12, 8, 9, 31),
        ),
        isEmpty,
      );
      expect(
        app.planNoticesDueBetween(
          DateTime(2026, 12, 13, 9, 25),
          DateTime(2026, 12, 13, 9, 31),
        ),
        hasLength(1),
      );
      await db.close();

      db = await FocusFlowDatabase.open(path: path);
      final reopened = createApp(await SqlitePlanRepository.load(db));
      addTearDown(reopened.dispose);
      expect(reopened.planById(key(5))?.status, PlanStatus.completed);
      expect(reopened.planById(key(8)), isNull);
      expect(reopened.planById(key(13))?.at, DateTime(2026, 12, 13, 10));
      final projected = reopened.planById(key(13))!;
      final undo = await reopened.movePlanWithUndo(
        projected, DateTime(2026, 12, 14, 11), allowConflict: false,
      );
      expect(undo, isNotNull);
      expect(reopened.planById(key(13))?.at, DateTime(2026, 12, 14, 11));
      expect(reopened.planById(key(13))?.occurrenceDay, DateTime(2026, 12, 13));
      expect(await undo!(), isTrue);
      expect(reopened.planById(key(13)), projected);
      expect((await SqlitePlanRepository.load(db)).findById(key(13)), isNull,
          reason: 'undo must remove a virtual occurrence override, not pin it');
      final version = reopened.planRuleTemplate(reopened.planById(key(13))!);
      expect(
        RecurrenceRule.decode(version!.recurrenceSpec!).frequency,
        RecurrenceFrequency.weekly,
      );
      expect(reopened.updatePlanSeries(seriesId, title: 'new global title',
          at: DateTime(2026, 12, 4, 11)), isTrue);
      expect(reopened.planById(key(4))?.title, 'new global title');
      expect(reopened.planById(key(13))?.title, 'new global title');
      expect(reopened.planById(key(13))?.at, DateTime(2026, 12, 13, 11));
      expect(reopened.planById(key(5))?.title, 'old cadence');
      expect(reopened.planById(key(9))?.title, 'protected explicit exception');
      expect(await reopened.stopPlanSeries(seriesId,
          effectiveFrom: DateTime(2026, 12, 13)), isTrue);
      expect(reopened.planById(key(6)), isNotNull);
      expect(reopened.planById(key(13)), isNull);
      expect(reopened.pendingPlannerItems(DateTime(2026, 12, 20))
          .any((plan) => plan.id == key(13)), isFalse);
      expect(reopened.planNoticesDueBetween(DateTime(2026, 12, 13, 10, 25),
          DateTime(2026, 12, 13, 10, 35)), isEmpty);
      expect(await reopened.deletePlanSeriesPreservingHistory(seriesId), isTrue);
      expect(reopened.planById(seriesId), isNull);
      expect(reopened.planById(key(6)), isNull);
      expect(reopened.planById(key(5))?.status, PlanStatus.completed);
      await db.close();
      db = await FocusFlowDatabase.open(path: path);
      final reloaded = createApp(await SqlitePlanRepository.load(db));
      addTearDown(reloaded.dispose);
      expect(reloaded.planSeriesById(seriesId)?.seriesArchived, isTrue);
      expect(reloaded.planById(key(5))?.status, PlanStatus.completed);
      expect(reloaded.planById(key(13)), isNull);
    },
  );
}
