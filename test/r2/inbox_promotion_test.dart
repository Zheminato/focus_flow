import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/r2/inbox_promotion.dart';
import 'package:focus_flow/shared/models/inbox_note.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';

void main() {
  final time = DateTime(2026, 12, 3, 17, 45);
  final note = InboxNote(
    id: 'fixture-note',
    content: 'Only synthetic text',
    createdAt: time,
    category: 'Fixture',
  );
  final plan = PlanEntry(
    id: 'fixture-plan',
    title: 'Synthetic converted plan',
    at: time,
    createdAt: time,
    schedule: PlanSchedule.deadline,
    deadline: time.add(const Duration(hours: 3)),
    deadlineHasTime: true,
  );
  final captured = <String, Object?>{
    'id': note.id,
    'content': note.content,
    'created_at': time.millisecondsSinceEpoch,
    'category': note.category,
  };
  late FocusFlowDatabase db;
  late R2InboxPromotion service;
  setUp(() async {
    if (!Platform.isWindows) return;
    final root = await Directory.systemTemp.createTemp(
      'focusflow-r2-promotion-',
    );
    db = await FocusFlowDatabase.open(path: '${root.path}/fixture.db');
    addTearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });
    service = R2InboxPromotion(db.db);
    await db.db.insert('inbox_notes', captured);
  });

  Future<R2InboxPromotionCode> promote({
    String request = 'fixture-1',
    bool remove = true,
  }) async => (await service.promote(
    requestId: request,
    expectedNote: note,
    candidate: plan,
    removeOriginal: remove,
  )).code;

  test(
    'persisted receipt replays, rejects mismatch, and undo restores exact note',
    () async {
      expect(await promote(), R2InboxPromotionCode.applied);
      expect(await promote(), R2InboxPromotionCode.replayed);
      expect(
        await promote(remove: false),
        R2InboxPromotionCode.requestMismatch,
      );
      expect(await db.countRows('plans'), 1);
      expect(await db.countRows('inbox_notes'), 0);
      expect(
        (await service.undo('fixture-1')).code,
        R2InboxPromotionCode.undone,
      );
      expect(await db.db.query('inbox_notes'), [captured]);
      expect(await db.countRows('plans'), 0);
      expect(await promote(), R2InboxPromotionCode.alreadyUndone);
      expect(
        (await service.undo('fixture-1')).code,
        R2InboxPromotionCode.alreadyUndone,
      );
      expect(
        (await service.undo('unseen')).code,
        R2InboxPromotionCode.missingReceipt,
      );
    },
    skip: !Platform.isWindows,
  );

  test(
    'rejects stale captures and does not overwrite either edited data on undo',
    () async {
      await db.db.update('inbox_notes', {'content': 'external edit'});
      expect(await promote(), R2InboxPromotionCode.noteChanged);
      expect(await db.countRows('plans'), 0);
      await db.db.update('inbox_notes', {'content': note.content});
      expect(await promote(), R2InboxPromotionCode.applied);
      await db.db.update('plans', {'title': 'external plan edit'});
      expect(
        (await service.undo('fixture-1')).code,
        R2InboxPromotionCode.planChanged,
      );
      expect(await db.countRows('inbox_notes'), 0);
      expect(
        (await db.db.query('plans')).single['title'],
        'external plan edit',
      );
      await db.db.update('plans', {'title': plan.title});
      await db.db.insert('inbox_notes', {
        ...captured,
        'content': 'external replacement',
      });
      expect(
        (await service.undo('fixture-1')).code,
        R2InboxPromotionCode.noteChanged,
      );
      expect(
        (await db.db.query('inbox_notes')).single['content'],
        'external replacement',
      );
      expect(await db.countRows('plans'), 1);
    },
    skip: !Platform.isWindows,
  );

  test('both halves roll back if persistence fails at the second write', () async {
    await db.db.execute(
      """CREATE TRIGGER reject_capture_remove BEFORE DELETE ON inbox_notes BEGIN
      SELECT RAISE(ABORT, 'fixture remove failure'); END""",
    );
    await expectLater(promote(), throwsA(isA<Exception>()));
    expect(await db.countRows('plans'), 0);
    expect(await db.db.query('inbox_notes'), [captured]);
    await db.db.execute('DROP TRIGGER reject_capture_remove');
    expect(await promote(), R2InboxPromotionCode.applied);
    await db.db.execute(
      """CREATE TRIGGER reject_plan_retract BEFORE DELETE ON plans BEGIN
      SELECT RAISE(ABORT, 'fixture retract failure'); END""",
    );
    await expectLater(service.undo('fixture-1'), throwsA(isA<Exception>()));
    expect(await db.countRows('plans'), 1);
    expect(await db.countRows('inbox_notes'), 0);
    await db.db.execute('DROP TRIGGER reject_plan_retract');
    expect((await service.undo('fixture-1')).code, R2InboxPromotionCode.undone);
  }, skip: !Platform.isWindows);

  test(
    'keep-note promotion checks candidate and leaves later note edits intact',
    () async {
      expect(
        () => service.promote(
          requestId: 'bad-candidate',
          expectedNote: note,
          candidate: plan.copyWith(title: ' '),
        ),
        throwsArgumentError,
      );
      expect(await promote(remove: false), R2InboxPromotionCode.applied);
      expect(
        await promote(request: 'second', remove: false),
        R2InboxPromotionCode.planAlreadyExists,
      );
      await db.db.update('inbox_notes', {'content': 'edit kept note'});
      expect(
        (await service.undo('fixture-1')).code,
        R2InboxPromotionCode.undone,
      );
      expect(
        (await db.db.query('inbox_notes')).single['content'],
        'edit kept note',
      );
    },
    skip: !Platform.isWindows,
  );
}
