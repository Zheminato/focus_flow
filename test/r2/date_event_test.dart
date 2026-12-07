import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/r2/data_baseline.dart';
import 'package:focus_flow/features/date_events/r2/date_event.dart';
import 'package:focus_flow/features/date_events/r2/date_event_repository.dart';

R2DateEvent event(
  String id, {
  String? title,
  String day = '2024-02-29',
  R2DateEventKind kind = R2DateEventKind.countdown,
  bool pinned = false,
  bool annual = false,
  R2DateEventUnit unit = R2DateEventUnit.days,
  int reminderLeadDays = 0,
  int? reminderMinutesOfDay,
}) => R2DateEvent(
  id: id,
  title: title ?? 'Fixture $id',
  originalDay: R2CivilDate.parse(day),
  kind: kind,
  pinned: pinned,
  annual: annual,
  unit: unit,
  note: 'Only synthetic data',
  colorArgb: 0xff123456,
  reminderLeadDays: reminderLeadDays,
  reminderMinutesOfDay: reminderMinutesOfDay,
);

void main() {
  test('civil date countdown, elapsed, exact day and cross-DST comparison', () {
    final due = event('due', day: '2026-03-22', unit: R2DateEventUnit.weeks);
    R2DateEventValue at(String day) =>
        evaluateR2DateEvent(due, R2CivilDate.parse(day));
    expect(at('2026-03-07').signedDaysUntil, 15);
    expect([at('2026-03-07').weeks, at('2026-03-07').remainingDays], [2, 1]);
    expect(at('2026-03-22').isToday, isTrue);
    expect(at('2026-03-23').signedDaysUntil, -1);
    expect(() => R2CivilDate.parse('2025-02-29'), throwsArgumentError);
  });

  test('annual leap birthday and anniversary follow Feb 28 then Feb 29', () {
    for (final kind in [
      R2DateEventKind.birthday,
      R2DateEventKind.anniversary,
    ]) {
      final dateEvent = event('leap', kind: kind, annual: true);
      R2DateEventValue at(String day) =>
          evaluateR2DateEvent(dateEvent, R2CivilDate.parse(day));
      expect(at('2024-02-28').signedDaysUntil, 1);
      expect(at('2025-02-28').isToday, isTrue);
      expect(at('2025-03-01').day.toString(), '2026-02-28');
      expect(at('2028-02-28').day.toString(), '2028-02-29');
      expect(at('2028-02-29').isToday, isTrue);
    }
  });

  test('SQLite CRUD, pins, reorder, archive, restore and dedicated reminder cleanup', () async {
    final root = await Directory.systemTemp.createTemp(
      'focusflow-r2-date-event-',
    );
    final path = '${root.path}/fixture.db';
    final db = await FocusFlowDatabase.open(path: path);
    addTearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });
    await migrateR2Baseline(db.db);
    final repo = R2DateEventRepository(db.db);
    await repo.create(event('a'));
    await repo.create(event('b'));
    await repo.create(
      event(
        'pin',
        kind: R2DateEventKind.birthday,
        pinned: true,
        annual: true,
        reminderLeadDays: 7,
        reminderMinutesOfDay: 540,
      ),
    );
    await expectLater(repo.create(event('a')), throwsA(isA<Exception>()));
    Future<List<String>> ids() async =>
        (await repo.list()).map((item) => item.id).toList();
    expect(await ids(), ['pin', 'a', 'b']);
    expect(await repo.update(event('a', title: 'Updated')), isTrue);
    expect((await repo.get('a'))?.title, 'Updated');
    expect((await repo.get('a'))?.colorArgb, 0xff123456);
    expect((await repo.list(kind: R2DateEventKind.birthday)).single.id, 'pin');
    await repo.reorder(['b', 'pin', 'a']);
    expect(await ids(), ['pin', 'b', 'a']);
    await expectLater(repo.reorder(['a', 'b', 'b']), throwsStateError);
    expect(await ids(), ['pin', 'b', 'a']);
    expect(await repo.archive('pin'), isTrue);
    expect(await ids(), ['b', 'a']);
    expect((await repo.list(archived: true)).single.id, 'pin');
    expect(await repo.restore('pin'), isTrue);
    expect(await ids(), ['pin', 'b', 'a']);

    await db.db.insert('r2_reminder_rules', {
      'id': 'r1',
      'date_event_id': 'b',
      'rule_json': '{}',
    });
    await db.db.insert('r2_reminder_deliveries', {
      'id': 'd1',
      'rule_id': 'r1',
      'occurrence_key': 'key',
      'due_at': 0,
      'state': 'pending',
      'dedupe_key': 'r1/key',
    });
    expect(await repo.delete('b'), isTrue);
    expect(await repo.delete('b'), isFalse);
    expect(await repo.get('b'), isNull);
    expect(await db.countRows('r2_reminder_rules'), 0);
    expect(await db.countRows('r2_reminder_deliveries'), 0);
    expect(await db.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    await db.close();
    final reopened = await FocusFlowDatabase.open(path: path);
    try {
      final restored = R2DateEventRepository(reopened.db);
      expect((await restored.list()).map((item) => item.id), ['pin', 'a']);
      expect((await restored.get('pin'))?.annual, isTrue);
      expect((await restored.get('pin'))?.reminderLeadDays, 7);
      expect((await restored.get('pin'))?.reminderMinutesOfDay, 540);
      expect((await restored.get('a'))?.reminderLeadDays, 0);
      expect(
        R2DateEventRepository.parseSyncPayload(
          R2DateEventRepository.syncPayload((await restored.get('pin'))!),
        )?.reminderLeadDays,
        7,
      );
    } finally {
      await reopened.close();
    }
  }, skip: !Platform.isWindows);
}
