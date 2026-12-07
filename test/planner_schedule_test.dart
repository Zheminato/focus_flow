import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/database_schema.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/plan_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

AppState fixtureApp({required DateTime now, PlanRepository? planRepository}) {
  return AppState.withRepositories(
    now: now,
    planRepository: planRepository,
    taskRepository: InMemoryTaskRepository(),
    noteRepository: InMemoryNoteRepository(),
  );
}

void main() {
  setUpAll(sqfliteFfiInit);
  final anchor = DateTime(2026, 12, 30, 9, 15);
  final first = DateTime(2026, 12, 30);
  final second = DateTime(2026, 12, 31);
  final third = DateTime(2027, 1, 1);
  final fourth = DateTime(2027, 1, 2);

  test('postponing a deadline plan preserves its hard deadline and status', () {
    final app = fixtureApp(now: first);
    addTearDown(app.dispose);
    final due = DateTime(2026, 12, 30, 23, 59);
    expect(
      app.createPlan(
        title: 'invalid',
        at: anchor,
        schedule: PlanSchedule.deadline,
      ),
      isNull,
    );
    expect(
      app.createPlan(
        title: 'invalid',
        at: anchor,
        schedule: PlanSchedule.deadline,
        deadline: first,
      ),
      isNull,
    );
    final created = app.createPlan(
      title: 'fixture',
      at: anchor,
      schedule: PlanSchedule.deadline,
      deadline: due,
    )!;
    expect(app.postponePlan(created.id), isTrue);
    expect(app.plansOn(first), isEmpty);
    var moved = app.plansOn(second).single;
    expect(moved.at, DateTime(2026, 12, 31, 9, 15));
    expect(moved.deadline, due);
    expect(
      app.updatePlan(moved.id, note: 'deadline in the past', deadline: due),
      isTrue,
    );
    expect(app.abandonPlan(moved.id), isTrue);
    moved = app.planById(moved.id)!;
    expect(moved.status, PlanStatus.abandoned);
    expect(moved.isDone, isFalse);
    expect(app.planCount, 0);
    expect(app.postponePlan(moved.id), isFalse);
    expect(app.setPlanStatus(moved.id, PlanStatus.pending), isTrue);
    expect(app.completePlan(moved.id), isTrue);
    expect(app.donePlanCount, 1);
    expect(
      app.updatePlan(moved.id, schedule: PlanSchedule.single, deadline: null),
      isTrue,
    );
    expect(app.planById(moved.id)!.deadline, isNull);
  });

  test(
    'daily completion, postpone and exclusion are isolated and reversible',
    () {
      final app = fixtureApp(now: first);
      addTearDown(app.dispose);
      final base = app.createPlan(
        id: 'fixture/complex daily',
        title: 'repeated',
        at: anchor,
        schedule: PlanSchedule.daily,
      )!;
      PlanEntry one(DateTime day) => app.plansOn(day).single;
      final firstId = one(first).id;
      expect(PlanEntry.parseOccurrenceId(firstId)?.seriesId, base.id);
      expect(app.completePlan(base.id), isFalse);
      expect(app.postponePlan(base.id), isFalse);
      expect(app.updatePlan(base.id, schedule: PlanSchedule.single), isFalse);
      expect(app.completePlan(firstId), isTrue);
      expect(one(first).status, PlanStatus.completed);
      expect(one(second).status, PlanStatus.pending);
      expect(app.abandonPlan(firstId), isTrue);
      expect(app.todayPlanCount, 0);
      expect(app.setPlanStatus(firstId, PlanStatus.pending), isTrue);
      expect(app.postponePlan(firstId), isTrue);
      expect(app.plansOn(first), isEmpty);
      final next = app.plansOn(second);
      expect(next, hasLength(2));
      expect(next.map((p) => p.occurrenceDay).toSet(), {first, second});
      expect(next.every((p) => p.at == DateTime(2026, 12, 31, 9, 15)), isTrue);
      final thirdId = one(third).id;
      expect(app.deletePlan(thirdId), isTrue);
      expect(app.planById(thirdId), isNull);
      expect(app.plansOn(third), isEmpty);
      expect(app.updatePlanSeries(firstId, title: 'renamed'), isTrue);
      expect(one(fourth).title, 'renamed');
      expect(app.planById(firstId)?.title, 'repeated');
    },
  );

  test('v3 SQLite is migrated without losing old plans and restores new states', () async {
    final temporary = await Directory.systemTemp.createTemp(
      'focusflow-planner-v3-',
    );
    addTearDown(() => temporary.delete(recursive: true));
    final path = '${temporary.path}${Platform.pathSeparator}old-v3.db';
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE plans (id TEXT PRIMARY KEY, title TEXT NOT NULL, '
            'at INTEGER NOT NULL, note TEXT NOT NULL DEFAULT \'\', quadrant TEXT NOT NULL, '
            'is_done INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL)',
          );
          await db.insert('plans', <String, Object?>{
            'id': 'old-single',
            'title': 'original title',
            'at': anchor.millisecondsSinceEpoch,
            'note': 'original note',
            'quadrant': Quadrant.urgentImportant.name,
            'is_done': 1,
            'created_at': first.millisecondsSinceEpoch,
          });
        },
      ),
    );
    await old.close();

    final db = await FocusFlowDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    expect(await db.db.getVersion(), kDatabaseVersion);
    expect(kDatabaseVersion, greaterThan(3));
    final plans = await SqlitePlanRepository.load(db);
    final state = fixtureApp(now: first, planRepository: plans);
    final preserved = PlanEntry(
      id: 'old-single',
      title: 'original title',
      at: anchor,
      note: 'original note',
      quadrant: Quadrant.urgentImportant,
      isDone: true,
      createdAt: first,
    );
    expect(state.planById('old-single'), preserved);
    final deadline = DateTime(2026, 12, 30, 23, 59);
    final due = state.createPlan(
      title: 'due fixture',
      at: anchor,
      schedule: PlanSchedule.deadline,
      deadline: deadline,
    )!;
    expect(state.postponePlan(due.id), isTrue);
    expect(state.abandonPlan(due.id), isTrue);
    final series = state.createPlan(
      title: 'daily fixture',
      at: anchor,
      schedule: PlanSchedule.daily,
      deadline: third,
      deadlineHasTime: true,
    )!;
    final completedId = PlanEntry.occurrenceId(series.id, first);
    final skippedId = PlanEntry.occurrenceId(series.id, second);
    final movedId = PlanEntry.occurrenceId(series.id, third);
    expect(state.completePlan(completedId), isTrue);
    expect(state.deletePlan(skippedId), isTrue);
    expect(state.postponePlan(movedId), isTrue);
    await plans.flush();
    state.dispose();
    await db.close();

    final reopened = await FocusFlowDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(reopened.close);
    final read = await SqlitePlanRepository.load(reopened);
    final restored = fixtureApp(now: first, planRepository: read);
    addTearDown(restored.dispose);
    expect(restored.planById('old-single'), preserved);
    expect(restored.planById(due.id)?.status, PlanStatus.abandoned);
    expect(restored.planById(due.id)?.deadline, deadline);
    expect(restored.planById(due.id)?.at, DateTime(2026, 12, 31, 9, 15));
    expect(restored.planById(completedId)?.isDone, isTrue);
    expect(restored.planById(series.id)?.deadline, third);
    expect(restored.planById(movedId)?.deadlineHasTime, isTrue);
    expect(restored.planById(movedId)?.effectiveDeadline, third);
    expect(restored.planById(skippedId), isNull);
    expect(restored.plansOn(second).where((p) => p.isOccurrence), isEmpty);
    expect(restored.plansOn(third), isEmpty);
    expect(
      restored.plansOn(fourth).map((p) => p.id),
      unorderedEquals([movedId, PlanEntry.occurrenceId(series.id, fourth)]),
    );

    // Backup serialization carries the actual business rows, not generated
    // dates. A restore must keep both the exclusion and plan hard deadline.
    final fromBackup = read
        .readAll()
        .map(
          (item) => PlanEntry.fromJson(jsonDecode(jsonEncode(item.toJson())))!,
        )
        .toList();
    expect(fromBackup, read.readAll());
    final snapshot = await FocusFlowDatabase.openInMemory(
      factory: databaseFactoryFfi,
    );
    addTearDown(snapshot.close);
    final snapshotPlans = await SqlitePlanRepository.load(snapshot);
    await snapshot.db.transaction(
      (txn) => snapshotPlans.replaceAllIn(txn, fromBackup),
    );
    await snapshotPlans.reload();
    final snapshotState = fixtureApp(now: first, planRepository: snapshotPlans);
    addTearDown(snapshotState.dispose);
    expect(snapshotState.planById(skippedId), isNull);
    expect(snapshotState.planById(due.id)?.deadline, deadline);
    expect(snapshotState.planById(movedId)?.deadline, third);
  });

  test(
    'daily hard due does not end repeat or change when rescheduling',
    () async {
      final app = fixtureApp(now: first);
      addTearDown(app.dispose);
      final series = app.createPlan(
        title: 'daily with deadline',
        at: anchor,
        schedule: PlanSchedule.daily,
        deadline: first,
        deadlineHasTime: false,
      )!;
      final original = PlanEntry.occurrenceId(series.id, first);
      final natural = PlanEntry.occurrenceId(series.id, third);
      expect(app.planRescheduleConflicts(original, third).map((p) => p.id), [
        natural,
      ]);
      expect(() => app.reschedulePlan(original, third), throwsStateError);
      expect(app.planById(original)?.day, first);
      expect(app.reschedulePlan(original, third, allowConflict: true), isTrue);
      expect(
        app.plansOn(third).map((p) => p.id),
        unorderedEquals([original, natural]),
      );
      expect(app.planById(original)?.at, DateTime(2027, 1, 1, 9, 15));
      expect(app.planById(original)?.deadline, first);
      expect(app.planById(original)?.effectiveDeadline?.day, 30);
      expect(app.planById(original)?.occurrenceDay, first);
      expect(await app.skipPlanOccurrence(original), isTrue);
      expect(app.planById(original), isNull);
      expect(app.plansOn(third).map((p) => p.id), [natural]);
      expect(app.planById(natural)?.status, PlanStatus.pending);
      expect(app.updatePlanSeries(series.id, deadline: null), isTrue);
      expect(app.planById(natural)?.deadline, isNull);
    },
  );

  test(
    'Today includes pending one-offs and caps past untouched daily items',
    () {
      final app = fixtureApp(now: fourth);
      addTearDown(app.dispose);
      final prior = app.createPlan(title: 'old one-off', at: anchor)!;
      final completed = app.createPlan(title: 'done', at: anchor)!;
      expect(app.completePlan(completed.id), isTrue);
      final series = app.createPlan(
        title: 'daily',
        at: anchor,
        schedule: PlanSchedule.daily,
      )!;
      final moved = PlanEntry.occurrenceId(series.id, first);
      expect(app.reschedulePlan(moved, second, allowConflict: true), isTrue);
      final due = app.createPlan(
        title: 'due today despite working slot moved into future',
        at: anchor,
        schedule: PlanSchedule.deadline,
        deadline: fourth,
        deadlineHasTime: true,
      )!;
      expect(app.reschedulePlan(due.id, DateTime(2027, 1, 3)), isTrue);
      expect(
        app.pendingPlannerItems(fourth).map((p) => p.id),
        unorderedEquals([
          prior.id,
          due.id,
          moved,
          PlanEntry.occurrenceId(series.id, third),
          PlanEntry.occurrenceId(series.id, fourth),
        ]),
      );
      expect(
        app.overduePlannerItems(DateTime(2027, 1, 2, 12)).map((p) => p.id),
        [due.id],
      );
    },
  );
}
