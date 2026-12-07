import 'package:sqflite/sqflite.dart';

import 'notice_projection.dart';

/// A user-requested delay is a new delivery, not a mutation of the rule.
class R2SnoozedNotice {
  const R2SnoozedNotice({required this.source, required this.fireAt});

  final R2Notice source;
  final DateTime fireAt;

  R2Notice presentation(String title) => R2Notice(
    kind: source.kind,
    targetId: source.targetId,
    occurrence: 'snooze/${source.key}',
    due: fireAt,
    title: title,
  );
}

/// A past delivery. This is not a reminder rule or a future snooze.
class R2NoticeHistoryEntry {
  const R2NoticeHistoryEntry({
    required this.key,
    required this.kind,
    required this.targetId,
    required this.title,
    required this.deliveredAt,
    required this.isRead,
  });

  final String key;
  final R2NoticeKind kind;
  final String targetId;
  final String title;
  final DateTime deliveredAt;
  final bool isRead;
}

/// Persists delivery admission before handing off to the OS. This prevents
/// repeated dispatch after a process restart. A known OS rejection releases
/// the claim; an ambiguous crash is not treated as proof of visible display.
class R2NoticeLedger {
  R2NoticeLedger(this._database);

  final Database _database;
  static const _table = 'r2_notice_delivery_ledger';

  static const _historyTable = 'r2_notice_history';
  static const _recentLimit = 100;
  static const _snoozeTable = 'r2_notice_snoozes';

  Future<void> ensure() async {
    await _database.execute('''
    CREATE TABLE IF NOT EXISTS r2_notice_delivery_ledger (
      id TEXT PRIMARY KEY NOT NULL,
      fire_at INTEGER NOT NULL,
      claimed_at INTEGER NOT NULL,
      state TEXT NOT NULL CHECK(state IN ('claimed', 'accepted'))
    )
  ''');
    await _database.execute('''
      CREATE TABLE IF NOT EXISTS r2_notice_snoozes (
        source_key TEXT PRIMARY KEY NOT NULL,
        kind TEXT NOT NULL CHECK(kind IN ('plan', 'dateEvent')),
        target_id TEXT NOT NULL,
        occurrence TEXT NOT NULL,
        source_at INTEGER NOT NULL,
        fire_at INTEGER NOT NULL
      )
    ''');
    await _database.execute('''
      CREATE TABLE IF NOT EXISTS r2_notice_history (
        id TEXT PRIMARY KEY NOT NULL,
        kind TEXT NOT NULL CHECK(kind IN ('plan', 'dateEvent')),
        target_id TEXT NOT NULL,
        title TEXT NOT NULL,
        delivered_at INTEGER NOT NULL,
        read_at INTEGER
      )
    ''');
  }

  Future<List<R2NoticeHistoryEntry>> recentHistory() async {
    final rows = await _database.query(
      _historyTable,
      orderBy: 'delivered_at DESC, id DESC',
      limit: _recentLimit,
    );
    return rows
        .map(
          (row) => R2NoticeHistoryEntry(
            key: row['id'] as String,
            kind: R2NoticeKind.values.byName(row['kind'] as String),
            targetId: row['target_id'] as String,
            title: row['title'] as String,
            deliveredAt: DateTime.fromMillisecondsSinceEpoch(
              row['delivered_at'] as int,
            ),
            isRead: row['read_at'] != null,
          ),
        )
        .toList(growable: false);
  }

  Future<bool> markHistoryRead(String? key, {required DateTime now}) async =>
      await _database.update(
        _historyTable,
        {'read_at': now.millisecondsSinceEpoch},
        where: key == null ? 'read_at IS NULL' : 'id = ? AND read_at IS NULL',
        whereArgs: key == null ? null : [key],
      ) >
      0;

  Future<void> scheduleSnooze(R2SnoozedNotice pending) => _database
      .insert(_snoozeTable, {
        'source_key': pending.source.key,
        'kind': pending.source.kind.name,
        'target_id': pending.source.targetId,
        'occurrence': pending.source.occurrence,
        'source_at': pending.source.due.microsecondsSinceEpoch,
        'fire_at': pending.fireAt.microsecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace)
      .then((_) {});

  Future<List<R2SnoozedNotice>> readySnoozes({
    required DateTime start,
    required DateTime end,
  }) => _database.transaction((tx) async {
    await tx.delete(
      _snoozeTable,
      where: 'fire_at < ?',
      whereArgs: [start.microsecondsSinceEpoch],
    );
    final rows = await tx.query(
      _snoozeTable,
      where: 'fire_at >= ? AND fire_at < ?',
      whereArgs: [start.microsecondsSinceEpoch, end.microsecondsSinceEpoch],
      orderBy: 'fire_at ASC',
      limit: 32,
    );
    return rows
        .map(
          (row) => R2SnoozedNotice(
            source: R2Notice(
              kind: R2NoticeKind.values.byName(row['kind'] as String),
              targetId: row['target_id'] as String,
              occurrence: row['occurrence'] as String,
              due: DateTime.fromMicrosecondsSinceEpoch(row['source_at'] as int),
              title: '',
            ),
            fireAt: DateTime.fromMicrosecondsSinceEpoch(row['fire_at'] as int),
          ),
        )
        .toList();
  });

  Future<void> clearSnooze(R2SnoozedNotice pending) => _database
      .delete(
        _snoozeTable,
        where: 'source_key = ? AND fire_at = ?',
        whereArgs: [pending.source.key, pending.fireAt.microsecondsSinceEpoch],
      )
      .then((_) {});

  Future<bool> dispatch(
    R2Notice notice, {
    required DateTime now,
    required Future<bool> Function(R2Notice) handoff,
  }) async {
    final claim = await _database.transaction((tx) async {
      final rows = await tx.query(
        _table,
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [notice.key],
        limit: 1,
      );
      if (rows.isNotEmpty) return false;
      await tx.insert(_table, {
        'id': notice.key,
        'fire_at': notice.due.millisecondsSinceEpoch,
        'claimed_at': now.millisecondsSinceEpoch,
        'state': 'claimed',
      }, conflictAlgorithm: ConflictAlgorithm.abort);
      return true;
    });
    if (!claim) return false;
    // A missing response is ambiguous: leave the claim intact. Only a known
    // negative result may be retried; an accepted handoff is not on-screen proof.
    final accepted = await handoff(notice);
    if (!accepted) {
      await _database.delete(
        _table,
        where: 'id = ? AND state = ?',
        whereArgs: [notice.key, 'claimed'],
      );
      return false;
    }
    await _database.transaction((tx) async {
      await tx.update(
        _table,
        {'state': 'accepted'},
        where: 'id = ?',
        whereArgs: [notice.key],
      );
      await tx.insert(_historyTable, {
        'id': notice.key,
        'kind': notice.kind.name,
        'target_id': notice.targetId,
        'title': notice.title,
        'delivered_at': now.millisecondsSinceEpoch,
      });
      // Trim only the user-facing history, never the dispatch dedupe ledger.
      await tx.rawDelete(
        'DELETE FROM $_historyTable WHERE id IN ('
        'SELECT id FROM $_historyTable ORDER BY delivered_at DESC, id DESC '
        'LIMIT -1 OFFSET $_recentLimit)',
      );
    });
    return true;
  }
}
