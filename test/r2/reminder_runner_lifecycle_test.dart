import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/r2/data_baseline.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_plan_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/features/date_events/r2/date_event_repository.dart';
import 'package:focus_flow/features/reminders/r2/notice_ledger.dart';
import 'package:focus_flow/features/reminders/r2/notice_projection.dart';
import 'package:focus_flow/features/reminders/r2/reminder_runner.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final due = DateTime(2026, 12, 8, 8, 45);
  final plan = PlanEntry(
    id: 'qa-plan',
    title: 'QA',
    at: due.add(const Duration(minutes: 15)),
    createdAt: due,
    reminderMinutes: 15,
  );
  const native = MethodChannel('focus_flow/plan_notice');

  test('scheduler hands off a snooze again after reopen, but not the source or queued copy twice', () async {
    final root = await Directory.systemTemp.createTemp('r2-notice-runner-');
    final path = root.path + '/fixture.db';
    var db = await FocusFlowDatabase.open(path: path);
    final state = AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      planRepository: InMemoryPlanRepository([plan]),
      now: due,
    );
    var now = due;
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(native, (call) async {
      expect(call.method, 'show');
      calls.add((call.arguments as Map)['noticeKey'] as String);
      return true;
    });
    R2ReminderRunner? live;
    addTearDown(() async {
      live?.stop();
      state.dispose();
      messenger.setMockMethodCallHandler(native, null);
      await db.close();
      await root.delete(recursive: true);
    });

    Future<R2ReminderRunner> start() async {
      await migrateR2Baseline(db.db);
      final ledger = R2NoticeLedger(db.db);
      await ledger.ensure();
      final runner = R2ReminderRunner(
        state,
        R2DateEventRepository(db.db),
        ledger,
        clock: () => now,
      );
      runner.start();
      live = runner;
      await runner.pollNow();
      return runner;
    }

    final original = r2PlanNotice(
      plan,
      start: due,
      end: due.add(const Duration(seconds: 1)),
    )!;
    var runner = await start();
    expect(calls, [original.key]);
    expect(
      await runner.snooze((
        kind: R2NoticeKind.plan,
        id: plan.id,
        source: original,
      ), const Duration(minutes: 10)),
      isTrue,
    );
    runner.stop();
    await db.close();
    db = await FocusFlowDatabase.open(path: path);

    now = due.add(const Duration(minutes: 9, seconds: 59));
    runner = await start();
    expect(calls, [original.key]);
    now = due.add(const Duration(minutes: 10));
    await runner.pollNow();
    expect(calls.length, 2);
    expect(calls[1], isNot(original.key));
    await runner.pollNow();
    expect(calls.length, 2);
    expect((await runner.recentHistory()).map((e) => e.key), calls.reversed);
  }, skip: !Platform.isWindows);

  test('scheduler suppresses abandoned and completed reminders, reschedules, and does not redeliver after undo', () async {
    final root = await Directory.systemTemp.createTemp('r2-notice-lifecycle-');
    final db = await FocusFlowDatabase.open(path: root.path + '/fixture.db');
    await migrateR2Baseline(db.db);
    final ledger = R2NoticeLedger(db.db);
    await ledger.ensure();
    var now = due;
    final state = AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      planRepository: InMemoryPlanRepository([plan]),
      now: due,
    );
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(native, (call) async {
      calls.add((call.arguments as Map)['noticeKey'] as String);
      return true;
    });
    final runner = R2ReminderRunner(
      state,
      R2DateEventRepository(db.db),
      ledger,
      clock: () => now,
    );
    addTearDown(() async {
      runner.stop();
      state.dispose();
      messenger.setMockMethodCallHandler(native, null);
      await db.close();
      await root.delete(recursive: true);
    });

    state.setPlanStatus(plan.id, PlanStatus.completed);
    runner.start();
    await runner.pollNow();
    expect(calls, isEmpty);
    state.setPlanStatus(plan.id, PlanStatus.abandoned);
    await runner.pollNow();
    expect(calls, isEmpty);
    state.setPlanStatus(plan.id, PlanStatus.pending);
    await runner.pollNow();
    expect(calls.length, 1);

    final originalKey = calls.single;
    final source = r2PlanNotice(
      plan,
      start: due,
      end: due.add(const Duration(seconds: 1)),
    )!;
    expect(
      await runner.snooze((
        kind: R2NoticeKind.plan,
        id: plan.id,
        source: source,
      ), const Duration(minutes: 10)),
      isTrue,
    );
    now = due.add(const Duration(minutes: 10));
    expect(
      state.updatePlan(plan.id, at: plan.at.add(const Duration(hours: 2))),
      isTrue,
    );
    await runner.pollNow();
    expect(calls.length, 1);
    expect(
      await ledger.readySnoozes(
        start: due,
        end: now.add(const Duration(seconds: 1)),
      ),
      isEmpty,
    );

    expect(state.updatePlan(plan.id, at: plan.at), isTrue);
    await runner.pollNow();
    expect(calls, [originalKey]);
    state.updatePlan(plan.id, at: plan.at.add(const Duration(hours: 2)));
    await runner.pollNow();
    now = due.add(const Duration(hours: 2));
    await runner.pollNow();
    expect(calls.length, 2);
    expect(calls[1], isNot(originalKey));
    state.setPlanStatus(plan.id, PlanStatus.completed);
    await runner.pollNow();
    state.setPlanStatus(plan.id, PlanStatus.pending);
    await runner.pollNow();
    expect(calls.length, 2);
  }, skip: !Platform.isWindows);
}
