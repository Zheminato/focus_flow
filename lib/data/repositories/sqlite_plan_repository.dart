import 'package:sqflite/sqflite.dart';

import '../../shared/models/plan_entry.dart';
import '../../shared/models/quadrant.dart';
import '../database/focus_flow_database.dart';
import '../database/write_queue.dart';
import '../sync/sync_change_log.dart';
import 'plan_repository.dart';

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

  static Future<List<Map<String, Object?>>> _query(
    FocusFlowDatabase database,
  ) {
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
    _writes.add(() => _database.db.transaction((Transaction txn) async {
      await txn.insert(
        'plans',
        _toRow(plan),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await SyncChangeLog.upsert(
        txn,
        entity: 'plans',
        id: plan.id,
        payload: plan.toJson(),
      );
    }));
  }

  @override
  void update(PlanEntry plan) {
    final int index = _plans.indexWhere((PlanEntry item) => item.id == plan.id);
    if (index == -1) {
      return;
    }
    _plans[index] = plan;
    _writes.add(() => _database.db.transaction((Transaction txn) async {
      await txn.update(
        'plans',
        _toRow(plan),
        where: 'id = ?',
        whereArgs: <Object?>[plan.id],
      );
      await SyncChangeLog.upsert(
        txn,
        entity: 'plans',
        id: plan.id,
        payload: plan.toJson(),
      );
    }));
  }

  @override
  bool delete(String id) {
    final int index = _plans.indexWhere((PlanEntry item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _plans.removeAt(index);
    _writes.add(() => _database.db.transaction((Transaction txn) async {
      await txn.delete('plans', where: 'id = ?', whereArgs: <Object?>[id]);
      await SyncChangeLog.delete(txn, entity: 'plans', id: id);
    }));
    return true;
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
        _toRow(plan),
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

  static Map<String, Object?> _toRow(PlanEntry plan) {
    return <String, Object?>{
      'id': plan.id,
      'title': plan.title,
      'at': plan.at.millisecondsSinceEpoch,
      'note': plan.note,
      'quadrant': plan.quadrant.name,
      'is_done': plan.isDone ? 1 : 0,
      'created_at': plan.createdAt.millisecondsSinceEpoch,
    };
  }

  static PlanEntry? _fromRow(Map<String, Object?> row) {
    final Object? id = row['id'];
    final Object? title = row['title'];
    final Object? at = row['at'];
    if (id is! String || id.isEmpty || title is! String || at is! int) {
      return null;
    }
    final Object? createdAt = row['created_at'];
    final DateTime atTime = DateTime.fromMillisecondsSinceEpoch(at);
    return PlanEntry(
      id: id,
      title: title,
      at: atTime,
      note: row['note'] is String ? row['note']! as String : '',
      quadrant: _quadrantOf(row['quadrant']),
      isDone: row['is_done'] == 1,
      createdAt: createdAt is int
          ? DateTime.fromMillisecondsSinceEpoch(createdAt)
          : atTime,
    );
  }

  static Quadrant _quadrantOf(Object? value) {
    if (value is String) {
      for (final Quadrant quadrant in Quadrant.values) {
        if (quadrant.name == value) {
          return quadrant;
        }
      }
    }
    return Quadrant.importantNotUrgent;
  }
}
