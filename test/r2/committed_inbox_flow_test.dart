import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_note_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/plans/r2/recurrence/recurrence_engine.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';

void main() {
  test('shared intake promotes and undoes inbox notes without partial UI/DB/sync state', () async {
    final folder = await Directory.systemTemp.createTemp('r2-inbox-flow-');
    final db = await FocusFlowDatabase.open(path: '${folder.path}/test.db');
    addTearDown(() async {
      await db.close();
      await folder.delete(recursive: true);
    });
    final plans = await SqlitePlanRepository.load(db);
    final notes = await SqliteNoteRepository.load(db);
    final anchor = DateTime(2026, 12, 2, 9);
    final app = AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(),
      noteRepository: notes,
      planRepository: plans,
      now: anchor,
    );
    addTearDown(app.dispose);
    app.addNote('保留原文');
    final note = app.notes.single;
    Future<int?> deleted(String entity, String id) async =>
        (await db.db.query(
              'sync_entities',
              where: 'entity = ? AND id = ?',
              whereArgs: [entity, id],
            )).singleOrNull?['deleted']
            as int?;
    await db.db.execute(
      "CREATE TRIGGER fail_inbox_conversion BEFORE DELETE ON inbox_notes BEGIN SELECT RAISE(ABORT, 'rollback'); END",
    );
    await expectLater(
      app.createPlanCommitted(
        id: 'failure',
        title: 'Test',
        at: anchor,
        originatingNote: note,
      ),
      throwsA(isA<Exception>()),
    );
    expect(app.notes.single, note);
    expect(plans.findById('failure'), isNull);
    expect(await deleted('plans', 'failure'), isNull);
    await db.db.execute('DROP TRIGGER fail_inbox_conversion');
    expect(
      (await app.createPlanCommitted(
        id: 'convert-once',
        title: 'Test',
        at: anchor,
        originatingNote: note,
      ))?.id,
      'convert-once',
    );
    expect(app.notes, isEmpty);
    expect(await deleted('notes', note.id), 1);
    expect(await deleted('plans', 'convert-once'), 0);
    expect(await app.undoCommittedInboxPromotion('convert-once'), isTrue);
    expect(app.notes.single.content, '保留原文');
    expect(plans.findById('convert-once'), isNull);
    expect(await deleted('notes', note.id), 0);
    expect(await deleted('plans', 'convert-once'), 1);
    final chain = await app.createPlanCommitted(
      id: 'completed-based',
      title: 'Chain',
      at: anchor,
      schedule: PlanSchedule.daily,
      recurrence: RecurrenceRule(
        frequency: RecurrenceFrequency.afterCompletion,
        interval: 3,
      ),
      originatingNote: app.notes.single,
    );
    expect(chain?.id, 'completed-based');
    final firstId = PlanEntry.chainOccurrenceId('completed-based', 1);
    expect(app.plansOn(anchor).single.id, firstId);
    expect(app.notes, isEmpty);
    expect(await app.undoCommittedInboxPromotion('completed-based'), isTrue);
    expect(app.plansOn(anchor), isEmpty);
    expect(app.notes.single.content, '保留原文');
    expect(await deleted('plans', firstId), 1);
    final recurring = await app.createPlanCommitted(
      id: 'fixed',
      title: 'Fixed',
      at: anchor,
      schedule: PlanSchedule.daily,
      recurrence: RecurrenceRule(
        frequency: RecurrenceFrequency.daily,
        count: 3,
      ),
      originatingNote: app.notes.single,
    );
    expect(recurring?.id, 'fixed');
    expect(app.completePlan(app.plansOn(anchor).single.id), isTrue);
    expect(await app.undoCommittedInboxPromotion('fixed'), isFalse);
    expect(app.notes, isEmpty);
    expect(app.plansOn(anchor).single.isDone, isTrue);
  }, skip: !Platform.isWindows);
}
