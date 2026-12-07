import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/plans/r2/recurrence/completion_recurrence.dart';
import 'package:focus_flow/features/plans/r2/recurrence/recurrence_engine.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/focus_session.dart';
import 'package:focus_flow/shared/models/plan_focus_link.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';

void main() {
  test(
    'completion-based lifecycle persists and leaves edited successors intact',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'r2-complete-lifecycle-',
      );
      final db = await FocusFlowDatabase.open(path: '${folder.path}/test.db');
      addTearDown(() async {
        await db.close();
        await folder.delete(recursive: true);
      });
      final repo = await SqlitePlanRepository.load(db);
      final anchor = DateTime(2026, 12, 2, 9);
      final app = AppState.withRepositories(
        taskRepository: InMemoryTaskRepository(),
        noteRepository: InMemoryNoteRepository(),
        planRepository: repo,
        now: anchor,
      );
      addTearDown(app.dispose);
      const id = 'repeat-from-finish';
      final first = PlanEntry.chainOccurrenceId(id, 1);
      final second = PlanEntry.chainOccurrenceId(id, 2);
      final third = PlanEntry.chainOccurrenceId(id, 3);
      final series = await app.createPlanCommitted(
        id: id,
        title: 'Follow-up',
        at: anchor,
        schedule: PlanSchedule.daily,
        recurrence: RecurrenceRule(
          frequency: RecurrenceFrequency.afterCompletion,
          interval: 3,
          count: 2,
        ),
      );
      expect(series?.id, id);
      expect(app.plansOn(anchor).single.id, first);
      expect(app.plansOn(DateTime(2026, 12, 3)), isEmpty);
      expect(
        app.completePlan(first),
        isFalse,
        reason: 'Legacy completion must not fork the series.',
      );
      expect(
        await app.changeCompletionOccurrence(
          first,
          CompletionAction.complete,
          now: DateTime(2026, 12, 4, 22),
        ),
        CompletionEffect.generate,
      );
      expect(app.planById(second)?.at, DateTime(2026, 12, 7, 9));
      expect(
        await app.changeCompletionOccurrence(first, CompletionAction.restore),
        CompletionEffect.restoreAndWithdraw,
      );
      expect(app.planById(second), isNull);
      expect(app.planById(first)?.status, PlanStatus.pending);
      expect(
        await app.changeCompletionOccurrence(
          first,
          CompletionAction.complete,
          now: DateTime(2026, 12, 2, 10),
        ),
        CompletionEffect.generate,
      );
      expect(app.updatePlan(second, title: 'Keep my edited task'), isTrue);
      expect(
        await app.changeCompletionOccurrence(first, CompletionAction.restore),
        CompletionEffect.historyConflict,
      );
      expect(
        await app.changeCompletionOccurrence(
          first,
          CompletionAction.restore,
          restoreIndependent: true,
        ),
        CompletionEffect.restore,
      );
      expect(
        await app.changeCompletionOccurrence(
          first,
          CompletionAction.restore,
          restoreIndependent: true,
        ),
        CompletionEffect.restore,
      );
      expect(app.plansOn(anchor).length, 2);
      expect(app.planById(first)?.isDone, isTrue);
      expect(app.planById(second)?.title, 'Keep my edited task');
      expect(
        await app.changeCompletionOccurrence(second, CompletionAction.skip),
        CompletionEffect.end,
      );
      expect(app.planById(third), isNull);
      final reopened = await SqlitePlanRepository.load(db);
      expect(reopened.findById(first)?.isDone, isTrue);
      expect(app.planById(second), isNull);
      expect(reopened.findById(second)?.status, PlanStatus.pending);
      expect(reopened.findById(second)?.skipped, isTrue);
      expect(reopened.findById(second)?.suppressed, isFalse);
      expect(reopened.findById(second)?.chainTouched, isTrue);
      expect(
        reopened
            .readAll()
            .where((plan) => !plan.isOccurrence && plan.id != id)
            .length,
        1,
      );
    },
    skip: !Platform.isWindows,
  );
  test('ordinal revision preserves same-day identity, focus link and finite count',
      () async {
    final folder = await Directory.systemTemp.createTemp('r2-ordinal-revision-');
    final path = '${folder.path}/isolated.db';
    var db = await FocusFlowDatabase.open(path: path);
    addTearDown(() async {
      await db.close();
      await folder.delete(recursive: true);
    });
    final anchor = DateTime(2026, 12, 7, 9);
    const id = 'r2-completion-version';
    String key(int ordinal) => PlanEntry.chainOccurrenceId(id, ordinal);
    final session = FocusSession(
      id: 'prior-focus-record',
      taskTitleSnapshot: 'original',
      mode: TimerMode.stopwatch,
      startedAt: anchor,
      endedAt: anchor.add(const Duration(minutes: 10)),
      actualFocusSeconds: 600,
      targetSeconds: 0,
      completionReason: FocusEndReason.earlyStop,
      planLink: PlanFocusLink(planId: key(2), titleSnapshot: 'original'),
      createdAt: anchor,
    );
    Future<AppState> create() async => AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      planRepository: await SqlitePlanRepository.load(db),
      sessions: [session],
      now: anchor,
    );
    final app = await create();
    addTearDown(app.dispose);
    final root = (await app.createPlanCommitted(id: id, title: 'original',
        at: anchor, schedule: PlanSchedule.daily, recurrence: RecurrenceRule(
        frequency: RecurrenceFrequency.afterCompletion, interval: 2, count: 4)))!;
    expect(await app.changeCompletionOccurrence(key(1), CompletionAction.complete,
        now: DateTime(2026, 12, 5, 19)), CompletionEffect.generate);
    final tail = app.planById(key(2))!;
    expect(tail.at, anchor, reason: 'ordinal 2 may share the first original date');
    final draft = app.completionSeriesDraft(tail)!;
    expect(RecurrenceRule.decode(draft.recurrenceSpec!).count, 3);
    Future<bool> revise() => app.saveCompletionSeriesRevision(
      expectedSeries: root, expectedOccurrence: tail,
      at: DateTime(2026, 12, 7, 11),
      title: 'ordinal version', note: '', deadline: null, deadlineHasTime: false,
      rule: RecurrenceRule(frequency: RecurrenceFrequency.afterCompletion,
          interval: 3, count: 2),
    );
    expect(await revise(), isTrue);
    expect(await revise(), isFalse, reason: 'must not overwrite newer version');
    expect(app.planById(key(1))?.status, PlanStatus.completed);
    expect(app.planById(key(2))?.at, anchor);
    expect(app.planById(key(2))?.title, 'original',
        reason: 'protect existing focus-linked current occurrence');
    expect(await app.changeCompletionOccurrence(key(1), CompletionAction.restore),
        CompletionEffect.historyConflict);
    await db.close();
    db = await FocusFlowDatabase.open(path: path);
    final reopened = await create();
    addTearDown(reopened.dispose);
    expect(await reopened.changeCompletionOccurrence(key(2), CompletionAction.complete,
        now: anchor), CompletionEffect.generate);
    expect(reopened.planById(key(3))?.at, DateTime(2026, 12, 10, 11));
    expect(reopened.planById(key(3))?.title, 'ordinal version');
    final editedRoot = reopened.planSeriesById(id)!;
    expect(await reopened.savePlanEditCommitted(expectedPlan: editedRoot,
        editSeries: true, title: 'globally renamed', at: editedRoot.at,
        note: editedRoot.note, schedule: PlanSchedule.daily, deadline: null,
        deadlineHasTime: false), isTrue);
    expect(reopened.planById(key(3))?.title, 'globally renamed');
    expect(reopened.planById(key(2))?.title, 'original');
    expect(await reopened.changeCompletionOccurrence(key(3), CompletionAction.complete,
        now: anchor), CompletionEffect.end);
    expect(reopened.planById(key(4)), isNull);
    expect(await reopened.deletePlanSeriesPreservingHistory(id), isTrue);
    expect(reopened.planById(key(2))?.status, PlanStatus.completed);
  }, skip: !Platform.isWindows);
}
