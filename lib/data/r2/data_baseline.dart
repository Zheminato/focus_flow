import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../shared/models/plan_entry.dart';
import '../database/database_schema.dart';

/// Additive R2 layout used by isolated preview startup and migration tests.
/// Local storage, backup format and sync wire versions advance independently.
const r2LocalLayoutVersion = 1;
const legacyBackupFormatVersion = 1;
const legacySyncWireVersion = 1;
const r2BackupFormatDraftVersion = 2;
const r2SyncWireDraftVersion = 2;

/// Envelope compatibility only; codecs and validation are not wired up.
bool canReadR2BackupFormat(int version) =>
    version == legacyBackupFormatVersion ||
    version == r2BackupFormatDraftVersion;

/// R2 must not silently merge into the legacy live sync directory.
bool canReadR2SyncWire(int version) => version == r2SyncWireDraftVersion;

const _ddl = <String>[
  'CREATE TABLE r2_baseline (version INTEGER NOT NULL CHECK (version = 1))',
  '''
  CREATE TABLE r2_plan (
    id TEXT PRIMARY KEY, title TEXT NOT NULL, note TEXT NOT NULL,
    quadrant TEXT NOT NULL, scheduled_at INTEGER NOT NULL, created_at INTEGER NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('pending','completed','abandoned')),
    deadline_at INTEGER, deadline_has_time INTEGER NOT NULL DEFAULT 0,
    deadline_local_day TEXT, legacy_snapshot TEXT
  )
  ''',
  '''
  CREATE TABLE r2_series (
    id TEXT PRIMARY KEY REFERENCES r2_plan(id), anchor_local_day TEXT NOT NULL,
    rule_json TEXT NOT NULL, revision INTEGER NOT NULL DEFAULT 1
  )
  ''',
  '''
  CREATE TABLE r2_occurrence (
    id TEXT PRIMARY KEY REFERENCES r2_plan(id),
    series_id TEXT NOT NULL REFERENCES r2_series(id),
    original_key TEXT NOT NULL, suppressed INTEGER NOT NULL DEFAULT 0,
    UNIQUE (series_id, original_key)
  )
  ''',
  '''
  CREATE TABLE r2_date_events (
    id TEXT PRIMARY KEY, original_local_day TEXT NOT NULL,
    title TEXT NOT NULL, kind TEXT NOT NULL, archived INTEGER NOT NULL DEFAULT 0,
    payload_json TEXT NOT NULL
  )
  ''',
  '''
  CREATE TABLE r2_reminder_rules (
    id TEXT PRIMARY KEY, plan_id TEXT REFERENCES r2_plan(id),
    date_event_id TEXT REFERENCES r2_date_events(id), rule_json TEXT NOT NULL,
    CHECK ((plan_id IS NULL) <> (date_event_id IS NULL))
  )
  ''',
  '''
  CREATE TABLE r2_reminder_deliveries (
    id TEXT PRIMARY KEY, rule_id TEXT NOT NULL REFERENCES r2_reminder_rules(id),
    occurrence_key TEXT NOT NULL, due_at INTEGER NOT NULL,
    state TEXT NOT NULL, dedupe_key TEXT NOT NULL UNIQUE
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS r2_session_plan_links (
    session_id TEXT PRIMARY KEY REFERENCES focus_sessions(id) ON DELETE CASCADE,
    plan_id TEXT, title_snapshot TEXT NOT NULL
  )
  ''',
];

class R2BaselineResult {
  const R2BaselineResult({
    required this.alreadyMigrated,
    required this.planRows,
    required this.seriesRows,
    required this.occurrenceRows,
  });

  final bool alreadyMigrated;
  final int planRows;
  final int seriesRows;
  final int occurrenceRows;
}

/// Copy a supported planner into additive tables in one transaction. Old rows,
/// SQLite user_version and sync revisions are unchanged. A standalone v4
/// fixture and the current upgraded host schema share the same planner columns.
/// Use only with an isolated profile; this is an idempotent one-shot copy.
Future<R2BaselineResult> migrateR2Baseline(Database db) => db.transaction((
  txn,
) async {
  final version = Sqflite.firstIntValue(
    await txn.rawQuery('PRAGMA user_version'),
  );
  if (version != 4 && version != kDatabaseVersion) {
    throw StateError('Unsupported SQLite schema for R2 planner migration.');
  }
  final markers = await txn.rawQuery(
    "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'r2_baseline'",
  );
  Future<int> count(String table) async =>
      Sqflite.firstIntValue(await txn.rawQuery('SELECT COUNT(*) FROM $table'))!;
  if (markers.isNotEmpty) {
    final marker = (await txn.query('r2_baseline')).single['version'];
    if (marker != r2LocalLayoutVersion) {
      throw StateError('Unsupported R2 baseline layout.');
    }
    return R2BaselineResult(
      alreadyMigrated: true,
      planRows: await count('r2_plan'),
      seriesRows: await count('r2_series'),
      occurrenceRows: await count('r2_occurrence'),
    );
  }

  for (final ddl in _ddl) {
    await txn.execute(ddl);
  }
  final knownSeries = <String>{};
  final overrides = <PlanEntry>[];
  final rows = await txn.query('plans', orderBy: 'id');
  for (final row in rows) {
    final raw = row['planner_metadata'];
    final metadata = raw == null
        ? <String, Object?>{}
        : jsonDecode(raw as String);
    if (metadata is! Map<String, dynamic>) {
      throw const FormatException('Malformed legacy planner metadata.');
    }
    final plan = PlanEntry.fromJson(<String, Object?>{
      ...metadata,
      'id': row['id'],
      'title': row['title'],
      'at': row['at'],
      'createdAt': row['created_at'],
      'note': row['note'],
      'quadrant': row['quadrant'],
      'isDone': row['is_done'] == 1,
    });
    if (plan == null) throw const FormatException('Malformed legacy plan row.');
    if ((metadata['seriesId'] != null || metadata['occurrenceDay'] != null) &&
        !plan.isOccurrence) {
      throw const FormatException('Legacy occurrence identity does not match.');
    }
    final deadline = plan.deadline;
    await txn.insert('r2_plan', <String, Object?>{
      'id': plan.id,
      'title': plan.title,
      'note': plan.note,
      'quadrant': plan.quadrant.name,
      'scheduled_at': plan.at.millisecondsSinceEpoch,
      'created_at': plan.createdAt.millisecondsSinceEpoch,
      'status': plan.status.name,
      'deadline_at': deadline?.millisecondsSinceEpoch,
      'deadline_has_time': plan.deadlineHasTime ? 1 : 0,
      'deadline_local_day': deadline == null || plan.deadlineHasTime
          ? null
          : _calendarKey(deadline.toLocal()),
      'legacy_snapshot': jsonEncode(row),
    });
    if (plan.isOccurrence) {
      overrides.add(plan);
    } else if (plan.schedule == PlanSchedule.daily) {
      knownSeries.add(plan.id);
      await txn.insert('r2_series', <String, Object?>{
        'id': plan.id,
        'anchor_local_day': _calendarKey(plan.at.toLocal()),
        'rule_json': '{"type":"daily","interval":1}',
      });
    }
  }
  for (final plan in overrides) {
    if (!knownSeries.contains(plan.seriesId)) {
      throw const FormatException('Legacy occurrence has no eligible series.');
    }
    await txn.insert('r2_occurrence', <String, Object?>{
      'id': plan.id,
      'series_id': plan.seriesId,
      'original_key': _calendarKey(plan.occurrenceDay!),
      'suppressed': plan.isExcluded ? 1 : 0,
    });
  }

  await txn.insert('r2_baseline', {'version': r2LocalLayoutVersion});
  return R2BaselineResult(
    alreadyMigrated: false,
    planRows: rows.length,
    seriesRows: knownSeries.length,
    occurrenceRows: overrides.length,
  );
});

String _calendarKey(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';
