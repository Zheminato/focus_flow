import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';

void main() {
  test(
    'commit predecessor and successor atomically, retaining newer history',
    () async {
      final folder = await Directory.systemTemp.createTemp('r2-transitions-');
      final db = await FocusFlowDatabase.open(path: '${folder.path}/test.db');
      addTearDown(() async {
        await db.close();
        await folder.delete(recursive: true);
      });
      final repo = await SqlitePlanRepository.load(db);
      final now = DateTime(2026, 12, 2, 9);
      final first = PlanEntry(
        id: 'first',
        title: 'First',
        at: now,
        createdAt: now,
      );
      final second = PlanEntry(
        id: 'second',
        title: 'Second',
        at: DateTime(2026, 12, 3, 9),
        createdAt: now,
      );
      final done = first.copyWith(status: PlanStatus.completed);
      final changes = [
        CommittedPlanTransition(id: first.id, before: first, after: done),
        CommittedPlanTransition(id: second.id, before: null, after: second),
      ];
      await repo.insertCommitted(first);
      await db.db.execute(
        "CREATE TRIGGER fail_successor BEFORE INSERT ON plans WHEN NEW.id = 'second' BEGIN SELECT RAISE(ABORT, 'fixture failure'); END",
      );
      await expectLater(
        repo.commitTransitions(changes),
        throwsA(isA<Exception>()),
      );
      expect(repo.findById(first.id)?.isDone, isFalse);
      expect(
        (await SqlitePlanRepository.load(db)).findById(first.id)?.isDone,
        isFalse,
      );
      expect(repo.findById(second.id), isNull);
      await db.db.execute('DROP TRIGGER fail_successor');
      expect(await repo.commitTransitions(changes), isTrue);
      expect(repo.findById(first.id)?.isDone, isTrue);
      expect(repo.findById(second.id), second);

      final secondWithHistory = second.copyWith(status: PlanStatus.completed);
      repo.update(secondWithHistory);
      final staleUndo = [
        CommittedPlanTransition(id: first.id, before: done, after: first),
        CommittedPlanTransition(id: second.id, before: second, after: null),
      ];
      expect(await repo.commitTransitions(staleUndo), isFalse);
      final reloaded = await SqlitePlanRepository.load(db);
      expect(reloaded.findById(first.id)?.isDone, isTrue);
      expect(reloaded.findById(second.id)?.isDone, isTrue);
    },
    skip: !Platform.isWindows,
  );
}
