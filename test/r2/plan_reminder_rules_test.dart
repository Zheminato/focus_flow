import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_plan_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/plans/r2/recurrence/recurrence_engine.dart';
import 'package:focus_flow/features/reminders/r2/notice_projection.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/plan_reminder.dart';

void main() {
  final anchor = DateTime(2026, 12, 4, 9);
  final hardDeadline = DateTime(2026, 12, 6);
  final absolute = DateTime(2026, 12, 4, 8, 45);
  final series = PlanEntry(
    id: 'series',
    title: 'Write report',
    at: anchor,
    createdAt: anchor,
    deadline: hardDeadline,
    schedule: PlanSchedule.daily,
    recurrenceSpec: RecurrenceRule(frequency: RecurrenceFrequency.daily)
        .encode(),
    reminderRules: [
      const PlanReminder.scheduled(15),
      const PlanReminder.deadline(60),
      PlanReminder.absolute(absolute),
    ],
  );

  test('legacy reminder keeps delivery key and an absolute time never follows a move', () {
    final once = series.copyWith(
      id: 'once',
      schedule: PlanSchedule.deadline,
      recurrenceSpec: null,
      deadlineHasTime: true,
    );
    final legacy = once.copyWith(reminderRules: [], reminderMinutes: 15);
    final start = DateTime(2026, 12, 3);
    final end = DateTime(2026, 12, 8);
    final actual = r2PlanNotices(once, start: start, end: end).toList();
    expect(actual.map((notice) => notice.due), [
      absolute,
      DateTime(2026, 12, 5, 23),
    ]);
    expect(actual.first.key, r2PlanNotice(legacy, start: start, end: end)!.key);
    final moved = r2PlanNotices(
      once.copyWith(at: anchor.add(const Duration(hours: 3))),
      start: start,
      end: end,
    );
    expect(
      moved.map((notice) => notice.due),
      containsAll([absolute, DateTime(2026, 12, 4, 11, 45)]),
    );
  });

  test('fixed reminders resolve distant deadlines and only the first fixed instant', () {
    final repository = InMemoryPlanRepository([series]);
    final state = AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      planRepository: repository,
      now: anchor,
    );
    addTearDown(state.dispose);
    List<R2Notice> within(DateTime time) => state
        .planNoticesDueBetween(
          time.subtract(const Duration(minutes: 1)),
          time.add(const Duration(minutes: 1)),
        )
        .toList();
    final firstId = PlanEntry.occurrenceId(series.id, series.day);
    final secondId = PlanEntry.occurrenceId(series.id, DateTime(2026, 12, 5));
    expect(within(absolute).map((notice) => notice.targetId), [firstId]);
    final firstDeadline = DateTime(
      2026,
      12,
      6,
      23,
    ).subtract(const Duration(microseconds: 1));
    expect(within(firstDeadline).map((notice) => notice.targetId), [firstId]);
    final secondDeadline = DateTime(
      2026,
      12,
      7,
      23,
    ).subtract(const Duration(microseconds: 1));
    expect(within(secondDeadline).map((notice) => notice.targetId), [secondId]);
    expect(state.planById(secondId)!.reminderRules, hasLength(2));
    final first = state.planById(firstId)!;
    repository.insert(first.copyWith(status: PlanStatus.abandoned));
    expect(within(absolute), isEmpty);
    repository.update(first);
    expect(within(absolute).map((notice) => notice.targetId), [firstId]);
  });

  test(
    'create rejects missing deadline and SQLite reload keeps all valid rules',
    () async {
      final root = await Directory.systemTemp.createTemp('r2-notice-rules-');
      final db = await FocusFlowDatabase.open(path: '${root.path}/fixture.db');
      addTearDown(db.close);
      final repository = await SqlitePlanRepository.load(db);
      final state = AppState.withRepositories(
        taskRepository: InMemoryTaskRepository(),
        noteRepository: InMemoryNoteRepository(),
        planRepository: repository,
        now: anchor,
      );
      addTearDown(state.dispose);
      expect(
        await state.createPlanCommitted(
          title: 'Invalid without deadline',
          at: anchor,
          reminderRules: const [PlanReminder.deadline(15)],
        ),
        isNull,
      );
      expect(repository.readAll(), isEmpty);
      final saved = await state.createPlanCommitted(
        title: series.title,
        at: anchor,
        deadline: hardDeadline,
        schedule: PlanSchedule.deadline,
        reminderRules: [...series.reminderRules, series.reminderRules.first],
      );
      expect(saved!.reminderRules, series.reminderRules);
      final reopened = await SqlitePlanRepository.load(db);
      final persisted = reopened.findById(saved.id)!;
      expect(persisted.at, saved.at);
      expect(persisted.plannerMetadata(), saved.plannerMetadata());
      expect(persisted.reminderRules, saved.reminderRules);
      expect(PlanEntry.fromJson(saved.toJson()), saved);
    },
    skip: !Platform.isWindows,
  );
}
