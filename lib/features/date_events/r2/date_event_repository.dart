import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:sqflite/sqflite.dart';

import 'date_event.dart';
import '../../../data/sync/sync_change_log.dart';

/// R2-only repository. Expects the offline baseline schema to exist.
/// No cookies, preferences, user profiles, or legacy tables are touched.
class R2DateEventRepository {
  R2DateEventRepository(this._db, {this.syncV2 = false});
  final bool syncV2;
  final Database _db;
  static const _table = 'r2_date_events';

  // Independent GUI and local-interface repository wrappers can reference
  // the same database. Notify it only after a successful transaction.
  static final _revisions = Expando<ValueNotifier<int>>();
  ValueNotifier<int> get _revision => _revisions[_db] ??= ValueNotifier(0);
  ValueListenable<int> get revision => _revision;

  Future<T> _published<T>(Future<T> operation) async {
    final value = await operation;
    if (value != false) _revision.value++;
    return value;
  }

  Future<bool> _matches(
    DatabaseExecutor tx,
    String id,
    R2DateEvent expected,
  ) async {
    final rows = await tx.query(
      _table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isNotEmpty &&
        jsonEncode(_encode(_decode(rows.single))) ==
            jsonEncode(_encode(expected));
  }

  Future<R2DateEvent?> get(String id) async {
    final rows = await _db.query(
      _table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _decode(rows.single);
  }

  /// A null [archived] lists both scopes; the default excludes archived rows.
  Future<List<R2DateEvent>> list({
    bool? archived = false,
    R2DateEventKind? kind,
  }) async {
    final filter = <String>[
      if (archived != null) 'archived = ?',
      if (kind != null) 'kind = ?',
    ];
    final rows = await _db.query(
      _table,
      where: filter.isEmpty ? null : filter.join(' AND '),
      whereArgs: [
        if (archived != null) archived ? 1 : 0,
        if (kind != null) kind.name,
      ],
    );
    return rows.map(_decode).toList()..sort((left, right) {
      if (left.archived != right.archived) return left.archived ? 1 : -1;
      if (left.pinned != right.pinned) return left.pinned ? -1 : 1;
      final byPosition = left.position.compareTo(right.position);
      return byPosition == 0 ? left.id.compareTo(right.id) : byPosition;
    });
  }

  Future<void> create(R2DateEvent event) => _published(
    _db.transaction((tx) async {
      await tx.insert(
        _table,
        _encode(event),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      if (syncV2) await _writeSync(tx, event);
    }),
  );

  /// Seed existing R2 rows once without overriding remote tombstones.
  Future<void> seedSync() => _db.transaction((tx) async {
    for (final row in await tx.query(_table)) {
      final event = _decode(row);
      if ((await tx.query(
        'sync_entities',
        columns: ['id'],
        where: 'entity = ? AND id = ?',
        whereArgs: ['dateEvents', event.id],
        limit: 1,
      )).isEmpty)
        await _writeSync(tx, event);
    }
  });

  static Future<void> _writeSync(Transaction tx, R2DateEvent event) =>
      SyncChangeLog.upsert(
        tx,
        entity: 'dateEvents',
        id: event.id,
        payload: _encode(event),
      );

  static Map<String, Object?> syncPayload(R2DateEvent event) => _encode(event);

  /// Replace only the R2 date-event scope; retain delivery history for records
  /// that still exist and let the enclosing transaction create tombstones.
  static Future<void> restoreBackupIn(
    Transaction tx,
    List<R2DateEvent> events,
  ) async {
    final keep = events.map((event) => event.id).toSet();
    for (final row in await tx.query(_table, columns: ['id'])) {
      final id = row['id'] as String;
      if (!keep.contains(id)) await deleteSyncIn(tx, id);
    }
    for (final event in events) {
      await applySyncIn(tx, event);
      await _writeSync(tx, event);
    }
  }

  static R2DateEvent? parseSyncPayload(Map<String, Object?> payload) {
    try {
      return _decode(payload);
    } catch (_) {
      return null;
    }
  }

  static Future<void> applySyncIn(Transaction tx, R2DateEvent event) async {
    final row = _encode(event);
    final updated = await tx.update(
      _table,
      row,
      where: 'id = ?',
      whereArgs: [event.id],
    );
    if (updated == 0)
      await tx.insert(_table, row, conflictAlgorithm: ConflictAlgorithm.abort);
  }

  Future<bool> update(R2DateEvent event, {R2DateEvent? expected}) => _published(
    _db.transaction((tx) async {
      if (expected != null && !await _matches(tx, event.id, expected))
        return false;
      final updated = await tx.update(
        _table,
        _encode(event),
        where: 'id = ?',
        whereArgs: [event.id],
      );
      if (updated != 1) return false;
      if (syncV2) await _writeSync(tx, event);
      return true;
    }),
  );

  Future<bool> archive(String id) => _setArchived(id, true);
  Future<bool> restore(String id) => _setArchived(id, false);

  Future<bool> _setArchived(String id, bool archived) => _published(
    _db.transaction((tx) async {
      final rows = await tx.query(
        _table,
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return false;
      final updated = _decode(rows.single).withPlacement(archived: archived);
      await tx.update(
        _table,
        _encode(updated),
        where: 'id = ?',
        whereArgs: [id],
      );
      if (syncV2) await _writeSync(tx, updated);
      return true;
    }),
  );

  /// Permanently deletes the record and its reminder rows in one transaction.
  /// The UI caller must obtain confirmation first; the expected version
  /// prevents deleting a changed event. Active R2 sync writes its tombstone
  /// in the same transaction as the event and reminders are removed.
  Future<bool> delete(String id, {R2DateEvent? expected}) => _published(
    _db.transaction((tx) async {
      if (expected != null && !await _matches(tx, id, expected)) return false;
      final removed = await deleteSyncIn(tx, id);
      if (removed && syncV2)
        await SyncChangeLog.delete(tx, entity: 'dateEvents', id: id);
      return removed;
    }),
  );

  static Future<bool> deleteSyncIn(Transaction txn, String id) async {
    final args = [id];
    await txn.delete(
      'r2_reminder_deliveries',
      where: 'rule_id IN (SELECT id FROM r2_reminder_rules WHERE date_event_id = ?)',
      whereArgs: args,
    );
    await txn.delete(
      'r2_reminder_rules',
      where: 'date_event_id = ?',
      whereArgs: args,
    );
    return await txn.delete(_table, where: 'id = ?', whereArgs: args) == 1;
  }

  /// Replace the full order within an archive scope. Pinned items always
  /// display ahead of unpinned ones; positions order both groups independently.
  Future<void> reorder(List<String> ids, {bool archived = false}) => _published(
    _db.transaction((txn) async {
      final current = await txn.query(
        _table,
        where: 'archived = ?',
        whereArgs: [archived ? 1 : 0],
      );
      final index = {for (final row in current) row['id'] as String: row};
      final order = ids.toSet();
      if (ids.length != order.length ||
          order.length != index.length ||
          !order.every(index.containsKey)) {
        throw StateError(
          'The event list changed; reload the full scope before reordering.',
        );
      }
      for (var position = 0; position < ids.length; position++) {
        final row = index[ids[position]]!;
        final payload = _payload(row)..['position'] = position;
        await txn.update(
          _table,
          {'payload_json': jsonEncode(payload)},
          where: 'id = ?',
          whereArgs: [ids[position]],
        );
        if (syncV2)
          await _writeSync(
            txn,
            _decode(index[ids[position]]!).withPlacement(position: position),
          );
      }
    }),
  );

  static Map<String, Object?> _encode(R2DateEvent event) => {
    'id': event.id,
    'title': event.title,
    'kind': event.kind.name,
    'original_local_day': event.originalDay.toString(),
    'archived': event.archived ? 1 : 0,
    'payload_json': jsonEncode({
      'annual': event.annual,
      'pinned': event.pinned,
      'position': event.position,
      'unit': event.unit.name,
      'note': event.note,
      'colorArgb': event.colorArgb,
      if (event.reminderMinutesOfDay != null)
        'reminderMinutesOfDay': event.reminderMinutesOfDay,
      if (event.reminderLeadDays > 0)
        'reminderLeadDays': event.reminderLeadDays,
    }),
  };

  static Map<String, Object?> _payload(Map<String, Object?> row) =>
      (jsonDecode(row['payload_json'] as String) as Map)
          .cast<String, Object?>();

  static R2DateEvent _decode(Map<String, Object?> row) {
    final payload = _payload(row);
    return R2DateEvent(
      id: row['id'] as String,
      title: row['title'] as String,
      kind: R2DateEventKind.values.byName(row['kind'] as String),
      originalDay: R2CivilDate.parse(row['original_local_day'] as String),
      archived: row['archived'] == 1,
      annual: payload['annual'] == true,
      pinned: payload['pinned'] == true,
      position: (payload['position'] as int?) ?? 0,
      unit: R2DateEventUnit.values.byName(
        (payload['unit'] as String?) ?? 'days',
      ),
      note: (payload['note'] as String?) ?? '',
      colorArgb: payload['colorArgb'] as int?,
      reminderMinutesOfDay: payload['reminderMinutesOfDay'] as int?,
      reminderLeadDays: payload['reminderLeadDays'] as int? ?? 0,
    );
  }
}
