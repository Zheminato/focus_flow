import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/sqlite_focus_session_repository.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/features/timer/domain/timer_state.dart';
import 'package:focus_flow/shared/models/focus_session.dart';
import 'package:focus_flow/shared/models/plan_focus_link.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';

void main() {
  const link = PlanFocusLink(
    planId: '@ffchain/example/4',
    titleSnapshot: 'Study history',
  );
  test(
    'plan snapshot round trips in active timer without corrupting old data',
    () {
      final plain = TimerState.initial();
      final encoded = plain.copyWith(planLink: link).toJson();
      expect(TimerState.fromJson(encoded)?.planLink, link);
      expect(
        TimerState.fromJson({...encoded, 'r2PlanLink': 'bad'})?.planLink,
        isNull,
      );
      expect(TimerState.fromJson(plain.toJson())?.mode, plain.mode);
      expect(
        TimerState.fromJson(encoded)?.copyWith(planLink: null).planLink,
        isNull,
      );
    },
  );
  test('session keeps concrete plan identity across SQLite reload and JSON restore', () async {
    final root = await Directory.systemTemp.createTemp('r2-focus-links-');
    final db = await FocusFlowDatabase.open(path: '${root.path}/test.db');
    addTearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });
    final repo = await SqliteFocusSessionRepository.load(db);
    final started = DateTime(2026, 12, 4, 9);
    final session = FocusSession(
      id: 'fixture-focus',
      taskTitleSnapshot: 'Countdown',
      mode: TimerMode.countdown,
      startedAt: started,
      endedAt: started.add(const Duration(minutes: 2)),
      actualFocusSeconds: 120,
      targetSeconds: 120,
      completionReason: FocusEndReason.targetReached,
      createdAt: started,
      planLink: link,
    );
    repo.insert(session);
    repo.insert(session);
    await repo.flush();
    final snapshot = (await SqliteFocusSessionRepository.load(db))
        .readAll()
        .single;
    expect(snapshot.planLink, link);
    final restored = FocusSession.fromJson(snapshot.toJson())!;
    expect(restored.planLink, link);
    await db.db.transaction((tx) => repo.replaceAllIn(tx, [restored]));
    await repo.reload();
    expect(repo.readAll().single.planLink, link);
    expect(repo.readAll().single.actualFocusSeconds, 120);
    final plans = await SqlitePlanRepository.load(db);
    final plan = PlanEntry(
      id: link.planId,
      title: 'Unedited occurrence',
      at: started,
      createdAt: started,
      seriesId: 'example',
      occurrenceDay: DateTime(started.year, started.month, started.day),
      chainOrdinal: 4,
      schedule: PlanSchedule.daily,
    );
    await plans.insertCommitted(plan);
    expect(
      (await SqlitePlanRepository.load(db)).findById(plan.id)?.chainOrdinal,
      4,
    );
    expect(
      await plans.commitTransitions([
        CommittedPlanTransition(id: plan.id, before: plan, after: null),
      ]),
      isFalse,
    );
    expect(plans.findById(plan.id)?.title, plan.title);
    expect(repo.readAll().single.planLink, link);
  }, skip: !Platform.isWindows);
}
