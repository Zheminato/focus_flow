import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/plans/r2/intake/natural_plan_parser.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';

void main() {
  test('parsed plan persists before the mirror is published, with rollback on disk failure', () async {
    final dir = await Directory.systemTemp.createTemp('r2-committed-plan-');
    final db = await FocusFlowDatabase.open(path: dir.path + '/fixture.db');
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    final date = DateTime(2026, 12, 3);
    final draft = const NaturalPlanParser().parse('明天上午九点复习控制系统', now: date);
    expect(draft.canSubmit, isTrue);
    final day = draft.value<DateTime>(PlanIntakeField.scheduleDate)!;
    final minute = draft.value<int>(PlanIntakeField.scheduleTime)!;
    final plan = PlanEntry(
      id: 'valid-intake',
      title: draft.title,
      at: DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60),
      createdAt: date,
    );
    final repo = await SqlitePlanRepository.load(db);
    await repo.insertCommitted(plan);
    expect(repo.readAll(), [plan]);
    final newReader = await SqlitePlanRepository.load(db);
    expect(newReader.findById(plan.id)?.title, '复习控制系统');
    expect(newReader.findById(plan.id)?.at.toLocal(), DateTime(2026, 12, 4, 9));
    await db.db.execute(
      "CREATE TRIGGER r2_test_fail BEFORE INSERT ON plans WHEN NEW.id = 'forced-error' BEGIN SELECT RAISE(ABORT, 'fixture failure'); END",
    );
    await expectLater(
      repo.insertCommitted(plan.copyWith(id: 'forced-error')),
      throwsA(isA<Exception>()),
    );
    expect(repo.readAll(), [plan]);
    expect(await db.countRows('plans'), 1);
  }, skip: !Platform.isWindows);
}
