import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/database/database_schema.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/r2/data_baseline.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';

void main() {
  Future<FocusFlowDatabase> fixture({int? version}) async {
    final root = await Directory.systemTemp.createTemp('focusflow-r2-v4-');
    final db = await FocusFlowDatabase.open(path: '${root.path}/focus_flow.db');
    if (version != null) await db.db.execute('PRAGMA user_version = $version');
    addTearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });
    return db;
  }

  Future<void> row(
    FocusFlowDatabase db,
    String id,
    DateTime at, {
    bool done = false,
    Object? metadata,
  }) => db.db
      .insert('plans', {
        'id': id,
        'title': 'Fixture $id',
        'at': at.millisecondsSinceEpoch,
        'quadrant': 'importantNotUrgent',
        'is_done': done ? 1 : 0,
        'created_at': at.millisecondsSinceEpoch,
        'planner_metadata': metadata is String
            ? metadata
            : jsonEncode(metadata),
      })
      .then((_) {});

  test('v4 normalized copy preserves legacy data, identifiers and fallback', () async {
    final db = await fixture(version: 4);
    final anchor = DateTime(2026, 12, 3, 10, 30);
    final due = DateTime(2026, 12, 3, 0);
    final day = DateTime(2026, 12, 4);
    final moved = DateTime(2026, 12, 5, 10, 30);
    final occurrence = PlanEntry.occurrenceId('series', day);
    final excluded = PlanEntry.occurrenceId('series', DateTime(2026, 12, 6));
    await row(
      db,
      'old-single',
      anchor,
      done: true,
      metadata: <String, Object?>{},
    );
    await row(
      db,
      'series',
      anchor,
      metadata: {
        'schedule': 'daily',
        'deadline': due.toUtc().toIso8601String(),
        'deadlineHasTime': false,
      },
    );
    await row(
      db,
      occurrence,
      moved,
      metadata: {
        'schedule': 'daily',
        'seriesId': 'series',
        'occurrenceDay': PlanEntry.dayKey(day),
        'status': 'abandoned',
      },
    );
    await row(
      db,
      excluded,
      anchor,
      metadata: {
        'schedule': 'daily',
        'seriesId': 'series',
        'occurrenceDay': PlanEntry.dayKey(DateTime(2026, 12, 6)),
        'suppressed': true,
      },
    );
    final before = await db.db.query('plans', orderBy: 'id');
    final first = await migrateR2Baseline(db.db);
    expect([first.planRows, first.seriesRows, first.occurrenceRows], [4, 1, 2]);
    expect(first.alreadyMigrated, isFalse);
    expect((await migrateR2Baseline(db.db)).alreadyMigrated, isTrue);
    expect(await db.db.query('plans', orderBy: 'id'), before);
    expect(
      (await db.db.rawQuery('PRAGMA user_version')).single.values.single,
      4,
    );
    expect(await db.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    final plans = {for (final r in await db.db.query('r2_plan')) r['id']: r};
    expect(plans.keys.toSet(), before.map((r) => r['id']).toSet());
    expect(plans['old-single']?['status'], 'completed');
    expect(plans['series']?['deadline_local_day'], '2026-12-03');
    expect(plans[occurrence]?['status'], 'abandoned');
    expect(plans[occurrence]?['scheduled_at'], moved.millisecondsSinceEpoch);
    final instances = {
      for (final r in await db.db.query('r2_occurrence')) r['id']: r,
    };
    expect(instances[occurrence]?['original_key'], '2026-12-04');
    expect(instances[occurrence]?['suppressed'], 0);
    expect(instances[excluded]?['suppressed'], 1);

    // Existing reader remains on legacy plans; the caller can reopen v4 without
    // downgrade. Never use an older executable on a future upgraded real DB.
    await db.close();
    final legacy = await FocusFlowDatabase.open(path: db.path);
    try {
      expect(await legacy.db.query('plans', orderBy: 'id'), before);
    } finally {
      await legacy.close();
    }
  }, skip: !Platform.isWindows);

  test(
    'malformed row rolls back table creation and enables safe retry',
    () async {
      final db = await fixture();
      await row(
        db,
        'good',
        DateTime(2026, 12, 3),
        metadata: <String, Object?>{},
      );
      await row(db, 'invalid', DateTime(2026, 12, 3), metadata: '{invalid');
      await expectLater(migrateR2Baseline(db.db), throwsFormatException);
      expect(
        await db.db.rawQuery(
          "SELECT name FROM sqlite_master WHERE name GLOB 'r2_*'",
        ),
        isEmpty,
      );
      expect(await db.countRows('plans'), 2);
      await db.db.update(
        'plans',
        {'planner_metadata': null},
        where: 'id = ?',
        whereArgs: ['invalid'],
      );
      final recovered = await migrateR2Baseline(db.db);
      expect(recovered.planRows, 2);
    },
    skip: !Platform.isWindows,
  );

  test(
    'current SQLite schema admits projection without changing user version',
    () async {
      final db = await fixture();
      await row(
        db,
        'v5-planner',
        DateTime(2026, 12, 4),
        metadata: <String, Object?>{},
      );
      final original = await db.db.query('plans');
      final first = await migrateR2Baseline(db.db);
      expect(first.planRows, 1);
      expect((await migrateR2Baseline(db.db)).alreadyMigrated, isTrue);
      expect(
        (await db.db.rawQuery('PRAGMA user_version')).single.values.single,
        kDatabaseVersion,
      );
      expect(await db.db.query('plans'), original);
      expect(await db.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
    skip: !Platform.isWindows,
  );

  test('draft backup accepts legacy while sync is isolated', () {
    expect(canReadR2BackupFormat(legacyBackupFormatVersion), isTrue);
    expect(canReadR2BackupFormat(r2BackupFormatDraftVersion), isTrue);
    expect(canReadR2BackupFormat(9), isFalse);
    expect(canReadR2SyncWire(legacySyncWireVersion), isFalse);
    expect(canReadR2SyncWire(r2SyncWireDraftVersion), isTrue);
  });
}
