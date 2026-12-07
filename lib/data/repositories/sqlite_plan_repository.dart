import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../shared/models/plan_entry.dart';
import '../../shared/models/inbox_note.dart';
import '../r2/inbox_promotion.dart';
import 'sqlite_note_repository.dart';
import 'sqlite_focus_session_repository.dart';
import '../database/focus_flow_database.dart';
import '../database/write_queue.dart';
import '../sync/sync_change_log.dart';
import 'plan_repository.dart';

/// Snapshot-guarded database transition for a single plan or occurrence.
class CommittedPlanTransition {
  const CommittedPlanTransition({
    required this.id,
    required this.before,
    required this.after,
  });

  final String id;
  final PlanEntry? before;
  final PlanEntry? after;
}

/// [PlanRepository] 的 SQLite 实现（启动加载 + 写穿透）。
class SqlitePlanRepository implements PlanRepository {
  SqlitePlanRepository._(this._database, this._plans);

  static Future<SqlitePlanRepository> load(FocusFlowDatabase database) async {
    final List<Map<String, Object?>> rows = await _query(database);
    final List<PlanEntry> plans = <PlanEntry>[];
    for (final Map<String, Object?> row in rows) {
      final PlanEntry? plan = _fromRow(row);
      if (plan != null) {
        plans.add(plan);
      }
    }
    return SqlitePlanRepository._(database, plans);
  }

  static Future<List<Map<String, Object?>>> _query(FocusFlowDatabase database) {
    return database.db.query('plans', orderBy: 'at ASC');
  }

  final FocusFlowDatabase _database;
  final List<PlanEntry> _plans;
  final WriteQueue _writes = WriteQueue();

  @override
  List<PlanEntry> readAll() => List<PlanEntry>.unmodifiable(_plans);

  @override
  PlanEntry? findById(String id) {
    for (final PlanEntry plan in _plans) {
      if (plan.id == id) {
        return plan;
      }
    }
    return null;
  }

  @override
  void insert(PlanEntry plan) {
    _plans.add(plan);
    _writes.add(
      () => _database.db.transaction((Transaction txn) async {
        await txn.insert(
          'plans',
          toDatabaseRow(plan),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await SyncChangeLog.upsert(
          txn,
          entity: 'plans',
          id: plan.id,
          payload: plan.toJson(),
        );
      }),
    );
  }

  @override
  void update(PlanEntry plan) {
    final int index = _plans.indexWhere((PlanEntry item) => item.id == plan.id);
    if (index == -1) {
      return;
    }
    _plans[index] = plan;
    _writes.add(
      () => _database.db.transaction((Transaction txn) async {
        await txn.update(
          'plans',
          toDatabaseRow(plan),
          where: 'id = ?',
          whereArgs: <Object?>[plan.id],
        );
        await SyncChangeLog.upsert(
          txn,
          entity: 'plans',
          id: plan.id,
          payload: plan.toJson(),
        );
      }),
    );
  }

  @override
  bool delete(String id) {
    final int index = _plans.indexWhere((PlanEntry item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _plans.removeAt(index);
    _writes.add(
      () => _database.db.transaction((Transaction txn) async {
        await txn.delete('plans', where: 'id = ?', whereArgs: <Object?>[id]);
        await SyncChangeLog.delete(txn, entity: 'plans', id: id);
      }),
    );
    return true;
  }

  /// R2 create commands publish to UI only after the disk transaction commits.
  Future<void> insertCommitted(PlanEntry plan) async {
    final inserted = await commitTransitions([
      CommittedPlanTransition(id: plan.id, before: null, after: plan),
    ]);
    if (!inserted) throw StateError('Planner ID already exists: ${plan.id}');
  }

  /// Commit related planner changes together. Each row must still match the
  /// caller's snapshot. A rejected transition publishes no change and does
  /// not overwrite a newer per-occurrence result.
  Future<bool> commitTransitions(List<CommittedPlanTransition> operations) {
    final changes = List<CommittedPlanTransition>.unmodifiable(operations);
    if (changes.isEmpty ||
        changes.map((change) => change.id).toSet().length != changes.length ||
        changes.any(
          (change) =>
              change.id.isEmpty ||
              (change.before == null && change.after == null) ||
              (change.before != null && change.before!.id != change.id) ||
              (change.after != null && change.after!.id != change.id),
        )) {
      throw ArgumentError.value(
        operations,
        'operations',
        'Invalid planner transition',
      );
    }
    return _writes.submit(() async {
      final committed = await _database.db.transaction((txn) async {
        for (final change in changes) {
          final rows = await txn.query(
            'plans',
            where: 'id = ?',
            whereArgs: [change.id],
            limit: 1,
          );
          final actual = rows.isEmpty ? null : _fromRow(rows.single);
          if (change.after == null &&
              await SqliteFocusSessionRepository.hasPlanHistory(txn, change.id))
            return false;
          if (rows.isNotEmpty && actual == null ||
              !_sameSnapshot(actual, change.before))
            return false;
        }
        for (final change in changes) {
          final next = change.after;
          if (_sameSnapshot(change.before, next)) continue;
          if (next == null) {
            await txn.delete('plans', where: 'id = ?', whereArgs: [change.id]);
            await SyncChangeLog.delete(txn, entity: 'plans', id: change.id);
          } else {
            if (change.before == null) {
              await txn.insert(
                'plans',
                toDatabaseRow(next),
                conflictAlgorithm: ConflictAlgorithm.abort,
              );
            } else {
              await txn.update(
                'plans',
                toDatabaseRow(next),
                where: 'id = ?',
                whereArgs: [change.id],
              );
            }
            await SyncChangeLog.upsert(
              txn,
              entity: 'plans',
              id: change.id,
              payload: next.toJson(),
            );
          }
        }
        return true;
      });
      if (committed) {
        for (final change in changes) {
          final index = _plans.indexWhere((p) => p.id == change.id);
          final current = index < 0 ? null : _plans[index];
          if (!_sameSnapshot(current, change.before)) continue;
          if (change.after == null) {
            _plans.removeAt(index);
          } else if (index < 0) {
            _plans.add(change.after!);
          } else {
            _plans[index] = change.after!;
          }
        }
      }
      return committed;
    });
  }

  static bool _sameSnapshot(PlanEntry? a, PlanEntry? b) {
    if (a == null || b == null) return a == b;
    final left = toDatabaseRow(a);
    final right = toDatabaseRow(b);
    return left.entries.every((entry) => right[entry.key] == entry.value);
  }

  Future<R2InboxPromotionResult> promoteNoteCommitted(
    SqliteNoteRepository notes,
    InboxNote note,
    PlanEntry candidate, {
    PlanEntry? firstOccurrence,
  }) {
    if (!notes.usesDatabase(_database))
      throw StateError('Planner and inbox use different databases.');
    return _writes.submit(
      () => notes.enqueuePromotion(() async {
        final result = await R2InboxPromotion(_database.db).promote(
          requestId: candidate.id,
          expectedNote: note,
          candidate: candidate,
          firstOccurrence: firstOccurrence,
        );
        if (result.code == R2InboxPromotionCode.applied ||
            result.code == R2InboxPromotionCode.replayed) {
          if (findById(candidate.id) == null) _plans.add(candidate);
          if (firstOccurrence != null && findById(firstOccurrence.id) == null)
            _plans.add(firstOccurrence);
          notes.publishPromotedNote(note);
        }
        return result;
      }),
    );
  }

  Future<R2InboxPromotionResult> undoNoteCommitted(
    SqliteNoteRepository notes,
    String requestId,
  ) {
    if (!notes.usesDatabase(_database))
      throw StateError('Planner and inbox use different databases.');
    return _writes.submit(
      () => notes.enqueuePromotion(() async {
        // Snapshot before I/O so a later optimistic edit is not removed from memory.
        final snapshot = findById(requestId);
        final first = findById(PlanEntry.chainOccurrenceId(requestId, 1));
        final result = await R2InboxPromotion(_database.db).undo(requestId);
        if (result.code == R2InboxPromotionCode.undone) {
          final index = _plans.indexWhere(
            (plan) => plan.id == result.planId && plan == snapshot,
          );
          if (index >= 0) _plans.removeAt(index);
          if (first != null) _plans.remove(first);
          if (result.restoredNote != null)
            notes.publishRestoredNote(result.restoredNote!);
        }
        return result;
      }),
    );
  }

  Future<void> flush() => _writes.flush();

  /// 数据被整体替换后重新读一遍内存镜像
  Future<void> reload() async {
    final List<Map<String, Object?>> rows = await _query(_database);
    _plans.clear();
    for (final Map<String, Object?> row in rows) {
      final PlanEntry? plan = _fromRow(row);
      if (plan != null) {
        _plans.add(plan);
      }
    }
  }

  /// 在自己的事务里清空并重写（导入备份用，不单独提交）
  Future<void> replaceAllIn(Transaction txn, List<PlanEntry> items) async {
    await txn.delete('plans');
    for (final PlanEntry plan in items) {
      await txn.insert(
        'plans',
        toDatabaseRow(plan),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await SyncChangeLog.upsert(
        txn,
        entity: 'plans',
        id: plan.id,
        payload: plan.toJson(),
      );
    }
  }

  static Map<String, Object?> toDatabaseRow(PlanEntry plan) {
    final metadata = plan.plannerMetadata();
    return <String, Object?>{
      'id': plan.id,
      'title': plan.title,
      'at': plan.at.millisecondsSinceEpoch,
      'note': plan.note,
      'quadrant': plan.quadrant.name,
      'is_done': plan.isDone ? 1 : 0,
      'created_at': plan.createdAt.millisecondsSinceEpoch,
      'planner_metadata': metadata.isEmpty ? null : jsonEncode(metadata),
    };
  }

  static PlanEntry? _fromRow(Map<String, Object?> row) {
    Map<String, Object?> metadata = const <String, Object?>{};
    final encoded = row['planner_metadata'];
    if (encoded is String) {
      try {
        final decoded = jsonDecode(encoded);
        if (decoded is Map<String, Object?>) metadata = decoded;
      } on FormatException {
        // Keep the original plan readable rather than losing a damaged row.
      }
    }
    return PlanEntry.fromJson(<String, Object?>{
      ...metadata,
      'id': row['id'],
      'title': row['title'],
      'at': row['at'],
      'note': row['note'],
      'quadrant': row['quadrant'],
      'isDone': row['is_done'] == 1,
      'createdAt': row['created_at'],
    });
  }
}
