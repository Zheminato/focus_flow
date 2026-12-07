import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../shared/models/focus_session.dart';
import '../../features/date_events/r2/date_event_repository.dart';
import '../../shared/models/inbox_note.dart';
import '../../shared/models/plan_entry.dart';
import '../../shared/models/task_item.dart';
import '../../shared/models/task_timer_config.dart';
import '../../shared/models/timer_group.dart';
import '../database/focus_flow_database.dart';
import '../repositories/sqlite_focus_session_repository.dart';
import '../repositories/sqlite_note_repository.dart';
import '../repositories/sqlite_plan_repository.dart';
import '../repositories/sqlite_task_repository.dart';
import '../repositories/sqlite_timer_group_repository.dart';
import 'sync_change_log.dart';
import 'sync_snapshot.dart';

class SyncSummary {
  const SyncSummary({
    this.added = 0,
    this.updated = 0,
    this.deleted = 0,
    this.conflicts = 0,
  });

  final int added;
  final int updated;
  final int deleted;
  final int conflicts;
}

/// 本地同步仓库：快照、合并、墓碑与冲突裁决。
///
/// 只依赖 SQLite 与 Repository，不依赖 WebDAV 或 UI。网络服务负责搬运快照，
/// 这里的合并永远是单个事务，失败不会留下半套数据。
class SyncStore {
  SyncStore({
    required this.database,
    required this.tasks,
    required this.plans,
    required this.notes,
    required this.groups,
    required this.sessions,
    this.wireVersion = 1,
  });

  final FocusFlowDatabase database;
  final SqliteTaskRepository tasks;
  final SqlitePlanRepository plans;
  final SqliteNoteRepository notes;
  final SqliteTimerGroupRepository groups;
  final SqliteFocusSessionRepository sessions;
  final int wireVersion;

  /// 把 V0.6.0 已有业务数据补进同步队列；只补缺失项，不改变既有版本。
  Future<void> bootstrap() async {
    await database.db.transaction((Transaction txn) async {
      for (final TaskItem item in tasks.readAll()) {
        await _bootstrapOne(txn, 'tasks', item.id, item.toJson());
      }
      for (final PlanEntry item in plans.readAll()) {
        await _bootstrapOne(txn, 'plans', item.id, item.toJson());
      }
      for (final InboxNote item in notes.readAll()) {
        await _bootstrapOne(txn, 'notes', item.id, item.toJson());
      }
      for (final TimerGroup item in groups.readAll()) {
        await _bootstrapOne(txn, 'groups', item.id, item.toJson());
      }
      for (final FocusSession item in sessions.readAll()) {
        await _bootstrapOne(txn, 'sessions', item.id, item.toJson());
      }
    });
  }

  Future<void> _bootstrapOne(
    Transaction txn,
    String kind,
    String id,
    Map<String, Object?> payload,
  ) async {
    final List<Map<String, Object?>> rows = await txn.rawQuery(
      'SELECT id FROM sync_entities WHERE entity = ? AND id = ?',
      <Object?>[kind, id],
    );
    if (rows.isNotEmpty) return;
    await txn.insert('sync_entities', <String, Object?>{
      'entity': kind,
      'id': id,
      'rev': 1,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
      'deleted': 0,
      'origin': 'legacy',
      'payload': jsonEncode(payload),
    });
  }

  Future<SyncSnapshot> createSnapshot({
    required String deviceId,
    required String deviceName,
    Map<String, Object?> preferences = const <String, Object?>{},
  }) async {
    return database.db.transaction((Transaction txn) async {
      final List<Map<String, Object?>> seqRows = await txn.rawQuery(
        "SELECT value FROM app_kv WHERE key = 'sync_sequence'",
      );
      final int sequence =
          (seqRows.isEmpty
              ? 0
              : int.tryParse(seqRows.first['value'] as String? ?? '') ?? 0) +
          1;
      await txn.insert('app_kv', <String, Object?>{
        'key': 'sync_sequence',
        'value': '$sequence',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      final List<Map<String, Object?>> rows = await txn.query(
        'sync_entities',
        orderBy: 'entity ASC, id ASC',
      );
      return SyncSnapshot(
        wireVersion: wireVersion,
        deviceId: deviceId,
        deviceName: deviceName,
        sequence: sequence,
        exportedAt: DateTime.now().toUtc(),
        preferences: preferences,
        entities: <SyncEntity>[
          for (final Map<String, Object?> row in rows)
            SyncEntity(
              kind: row['entity'] as String,
              id: row['id'] as String,
              rev: row['rev'] as int,
              updatedAt: DateTime.fromMillisecondsSinceEpoch(
                row['updated_at'] as int,
                isUtc: true,
              ),
              deleted: row['deleted'] == 1,
              origin: (row['origin'] as String?)?.isNotEmpty == true
                  ? row['origin'] as String
                  : deviceId,
              payload: row['payload'] is String
                  ? (jsonDecode(row['payload'] as String) as Map)
                        .map<String, Object?>(
                          (Object? k, Object? v) =>
                              MapEntry<String, Object?>('$k', v),
                        )
                  : null,
            ),
        ],
      );
    });
  }

  Future<SyncSummary> merge(SyncSnapshot remote) async {
    if (remote.wireVersion != wireVersion)
      throw const FormatException('同步快照版本不兼容');
    // 先在事务外把 payload 全部解析一遍，损坏快照不会触碰本地数据。
    final Map<String, Map<String, Object?>> parsed =
        <String, Map<String, Object?>>{};
    for (final SyncEntity entity in remote.entities) {
      if (wireVersion == 2 &&
          !const {
            'plans',
            'tasks',
            'groups',
            'notes',
            'sessions',
            'dateEvents',
          }.contains(entity.kind)) {
        throw const FormatException('新版同步快照包含不支持的实体');
      }
      if (wireVersion != 2 && entity.kind == 'dateEvents')
        throw const FormatException('旧版同步不接收倒数日');
      if (entity.deleted) continue;
      final Map<String, Object?>? payload = entity.payload;
      if (payload == null ||
          (wireVersion == 2 && payload['id'] != entity.id) ||
          !_validPayload(entity.kind, payload)) {
        throw FormatException('实体 ${entity.kind}:${entity.id} 内容损坏');
      }
      parsed['${entity.kind}:${entity.id}'] = payload;
    }

    return database.db.transaction((Transaction txn) async {
      int added = 0;
      int updated = 0;
      int deleted = 0;
      int conflicts = 0;
      final List<SyncEntity> ordered = <SyncEntity>[
        ...remote.entities.where((SyncEntity e) => e.kind == 'tasks'),
        ...remote.entities.where((SyncEntity e) => e.kind == 'plans'),
        ...remote.entities.where((SyncEntity e) => e.kind == 'notes'),
        ...remote.entities.where((SyncEntity e) => e.kind == 'groups'),
        ...remote.entities.where((SyncEntity e) => e.kind == 'sessions'),
        ...remote.entities.where((SyncEntity e) => e.kind == 'dateEvents'),
      ];
      for (final SyncEntity incoming in ordered) {
        final List<Map<String, Object?>> rows = await txn.rawQuery(
          'SELECT * FROM sync_entities WHERE entity = ? AND id = ?',
          <Object?>[incoming.kind, incoming.id],
        );
        if (rows.isEmpty) {
          if (!incoming.deleted) {
            await _apply(
              txn,
              incoming,
              parsed['${incoming.kind}:${incoming.id}']!,
            );
            added++;
          } else {
            await _writeMeta(txn, incoming);
            deleted++;
          }
          continue;
        }
        final Map<String, Object?> local = rows.first;
        final int localRev = local['rev'] as int;
        if (incoming.rev < localRev) continue;
        final Map<String, Object?>? localPayload = local['payload'] is String
            ? (jsonDecode(local['payload'] as String) as Map)
                  .map<String, Object?>(
                    (Object? k, Object? v) =>
                        MapEntry<String, Object?>('$k', v),
                  )
            : null;
        final bool same = local['deleted'] == 1
            ? incoming.deleted
            : !incoming.deleted &&
                  _canonical(localPayload) == _canonical(incoming.payload);
        if (incoming.rev == localRev) {
          if (!same) {
            await _recordConflict(txn, incoming, localPayload, localRev);
            conflicts++;
          }
          continue;
        }
        await _apply(txn, incoming, parsed['${incoming.kind}:${incoming.id}']);
        if (incoming.deleted) {
          deleted++;
        } else if (same) {
          // 同内容版本推进只更新元数据
        } else {
          updated++;
        }
      }
      return SyncSummary(
        added: added,
        updated: updated,
        deleted: deleted,
        conflicts: conflicts,
      );
    });
  }

  bool _validPayload(String kind, Map<String, Object?> p) {
    final Object? id = p['id'];
    if (id is! String || id.isEmpty) return false;
    return switch (kind) {
      'tasks' => TaskItem.fromJson(p) != null,
      'plans' => PlanEntry.fromJson(p) != null,
      'notes' => InboxNote.fromJson(p) != null,
      'groups' => TimerGroup.fromJson(p) != null,
      'sessions' => FocusSession.fromJson(p) != null,
      'dateEvents' => R2DateEventRepository.parseSyncPayload(p) != null,
      _ => false,
    };
  }

  String _canonical(Map<String, Object?>? value) {
    if (value == null) return 'null';
    final Map<String, Object?> sorted = <String, Object?>{
      for (final String key in value.keys.toList()..sort())
        key: _normalize(value[key]),
    };
    return jsonEncode(sorted);
  }

  Object? _normalize(Object? value) {
    if (value is Map) {
      return <String, Object?>{
        for (final Object? key
            in (value.keys.toList()
              ..sort((Object? a, Object? b) => '$a'.compareTo('$b'))))
          '$key': _normalize(value[key]),
      };
    }
    if (value is List) return value.map(_normalize).toList();
    return value;
  }

  Future<void> _recordConflict(
    Transaction txn,
    SyncEntity remote,
    Map<String, Object?>? localPayload,
    int localRev,
  ) async {
    final localJson = wireVersion == 2
        ? _canonical(localPayload)
        : jsonEncode(localPayload);
    final remoteJson = wireVersion == 2
        ? _canonical(remote.payload)
        : jsonEncode(remote.payload);
    if (wireVersion == 2) {
      final existing = await txn.query(
        'sync_conflicts',
        columns: ['id'],
        where:
            'resolved = 0 AND entity = ? AND entity_id = ? AND '
            'local_rev = ? AND remote_rev = ? AND local_json = ? AND remote_json = ?',
        whereArgs: [
          remote.kind,
          remote.id,
          localRev,
          remote.rev,
          localJson,
          remoteJson,
        ],
        limit: 1,
      );
      if (existing.isNotEmpty) return;
    }
    final String id =
        'conflict_${DateTime.now().microsecondsSinceEpoch}_${remote.id}';
    await txn.insert('sync_conflicts', <String, Object?>{
      'id': id,
      'entity': remote.kind,
      'entity_id': remote.id,
      'local_json': localJson,
      'remote_json': remoteJson,
      'local_rev': localRev,
      'remote_rev': remote.rev,
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'resolved': 0,
    });
  }

  Future<List<Map<String, Object?>>> openConflicts() async {
    final List<Map<String, Object?>> rows = await database.db.query(
      'sync_conflicts',
      where: 'resolved = 0',
      orderBy: 'created_at DESC',
    );
    return rows;
  }

  Future<void> resolveConflict(String id, {required bool useRemote}) async {
    await database.db.transaction((Transaction txn) async {
      final List<Map<String, Object?>> rows = await txn.query(
        'sync_conflicts',
        where: 'id = ? AND resolved = 0',
        whereArgs: <Object?>[id],
      );
      if (rows.isEmpty) return;
      final Map<String, Object?> row = rows.first;
      if (wireVersion == 2) {
        final current = (await txn.query(
          'sync_entities',
          where: 'entity = ? AND id = ?',
          whereArgs: [row['entity'], row['entity_id']],
          limit: 1,
        )).singleOrNull;
        if (current == null) throw StateError('同步记录已变更，请重新检查冲突');
        final currentRev = current['rev'] as int;
        if (useRemote && currentRev != row['local_rev']) {
          throw StateError('本地数据在查看冲突后已变更；未覆盖本地数据');
        }
        final raw =
            (useRemote ? row['remote_json'] : current['payload']) as String?;
        final data = raw == null ? null : jsonDecode(raw);
        final payload = data is Map<String, Object?> ? data : null;
        final peerRev = row['remote_rev'] as int;
        final chosen = SyncEntity(
          kind: row['entity'] as String,
          id: row['entity_id'] as String,
          rev: (currentRev > peerRev ? currentRev : peerRev) + 1,
          updatedAt: DateTime.now().toUtc(),
          deleted: payload == null,
          origin: SyncChangeLog.deviceId,
          payload: payload,
        );
        if (useRemote) {
          await _apply(txn, chosen, payload);
        } else {
          await _writeMeta(txn, chosen);
        }
      } else if (useRemote) {
        final Map<String, Object?>? payload = row['remote_json'] == 'null'
            ? null
            : (jsonDecode(row['remote_json'] as String) as Map)
                  .map<String, Object?>(
                    (Object? k, Object? v) =>
                        MapEntry<String, Object?>('$k', v),
                  );
        final int rev =
            ((row['local_rev'] as int) > (row['remote_rev'] as int)
                ? row['local_rev'] as int
                : row['remote_rev'] as int) +
            1;
        final SyncEntity chosen = SyncEntity(
          kind: row['entity'] as String,
          id: row['entity_id'] as String,
          rev: rev,
          updatedAt: DateTime.now().toUtc(),
          deleted: payload == null,
          origin: SyncChangeLog.deviceId,
          payload: payload,
        );
        await _apply(txn, chosen, payload);
      }
      await txn.update(
        'sync_conflicts',
        <String, Object?>{'resolved': 1},
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );
    });
    await reloadAll();
  }

  Future<void> _apply(
    Transaction txn,
    SyncEntity entity,
    Map<String, Object?>? payload,
  ) async {
    if (entity.deleted || payload == null) {
      await _deleteBusiness(txn, entity.kind, entity.id);
    } else {
      await _writeBusiness(txn, entity.kind, payload);
    }
    await _writeMeta(txn, entity);
  }

  Future<void> _writeMeta(Transaction txn, SyncEntity entity) async {
    await txn.insert('sync_entities', <String, Object?>{
      'entity': entity.kind,
      'id': entity.id,
      'rev': entity.rev,
      'updated_at': entity.updatedAt.millisecondsSinceEpoch,
      'deleted': entity.deleted ? 1 : 0,
      'origin': entity.origin,
      'payload': entity.payload == null ? null : jsonEncode(entity.payload),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> _deleteBusiness(Transaction txn, String kind, String id) async {
    switch (kind) {
      case 'tasks':
        await txn.delete('tasks', where: 'id = ?', whereArgs: <Object?>[id]);
      case 'plans':
        await txn.delete('plans', where: 'id = ?', whereArgs: <Object?>[id]);
      case 'notes':
        await txn.delete(
          'inbox_notes',
          where: 'id = ?',
          whereArgs: <Object?>[id],
        );
      case 'groups':
        await txn.delete(
          'timer_group_items',
          where: 'group_id = ?',
          whereArgs: <Object?>[id],
        );
        await txn.delete(
          'timer_groups',
          where: 'id = ?',
          whereArgs: <Object?>[id],
        );
      case 'dateEvents':
        await R2DateEventRepository.deleteSyncIn(txn, id);
      case 'sessions':
        await txn.delete(
          'focus_sessions',
          where: 'id = ?',
          whereArgs: <Object?>[id],
        );
    }
  }

  Future<void> _writeBusiness(
    Transaction txn,
    String kind,
    Map<String, Object?> payload,
  ) async {
    switch (kind) {
      case 'tasks':
        final TaskItem item = TaskItem.fromJson(payload)!;
        final DateTime created = item.createdAt;
        await txn.insert('tasks', <String, Object?>{
          'id': item.id,
          'title': item.title,
          'created_at': created.millisecondsSinceEpoch,
          'quadrant': item.quadrant.name,
          'tag': item.tag,
          'is_done': item.isDone ? 1 : 0,
          'sort_order': created.millisecondsSinceEpoch,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        final TaskTimerConfig c = item.timerConfig;
        await txn.insert('task_timer_configs', <String, Object?>{
          'task_id': item.id,
          'mode': c.mode.storageValue,
          'countdown_minutes': c.countdownMinutes,
          'focus_minutes': c.focusMinutes,
          'short_break_minutes': c.shortBreakMinutes,
          'long_break_minutes': c.longBreakMinutes,
          'long_break_interval': c.longBreakInterval,
          'target_focus_rounds': c.targetFocusRounds,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      case 'plans':
        final PlanEntry item = PlanEntry.fromJson(payload)!;
        await txn.insert(
          'plans',
          SqlitePlanRepository.toDatabaseRow(item),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      case 'notes':
        final InboxNote item = InboxNote.fromJson(payload)!;
        await txn.insert('inbox_notes', <String, Object?>{
          'id': item.id,
          'content': item.content,
          'created_at': item.createdAt.millisecondsSinceEpoch,
          'category': item.category,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      case 'groups':
        final TimerGroup item = TimerGroup.fromJson(payload)!;
        await txn.insert('timer_groups', <String, Object?>{
          'id': item.id,
          'title': item.title,
          'created_at': item.createdAt.millisecondsSinceEpoch,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        await txn.delete(
          'timer_group_items',
          where: 'group_id = ?',
          whereArgs: <Object?>[item.id],
        );
        final Set<String> taskIds = (await txn.query(
          'tasks',
          columns: <String>['id'],
        )).map((Map<String, Object?> r) => r['id'] as String).toSet();
        int position = 0;
        for (final String taskId in item.taskIds) {
          if (!taskIds.contains(taskId)) continue;
          await txn.insert('timer_group_items', <String, Object?>{
            'group_id': item.id,
            'task_id': taskId,
            'position': position++,
          });
        }
      case 'dateEvents':
        final date = R2DateEventRepository.parseSyncPayload(payload)!;
        await R2DateEventRepository.applySyncIn(txn, date);
      case 'sessions':
        final FocusSession item = FocusSession.fromJson(payload)!;
        await SqliteFocusSessionRepository.applySnapshotRowIn(txn, item);
      default:
        throw const FormatException('未知实体类型');
    }
  }

  Future<void> reloadAll() async {
    await tasks.reload();
    await plans.reload();
    await notes.reload();
    await groups.reload();
    await sessions.reload();
  }
}
