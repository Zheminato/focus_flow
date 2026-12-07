import 'package:sqflite/sqflite.dart';

import '../../shared/models/plan_entry.dart';
import '../../shared/models/quadrant.dart';
import '../database/focus_flow_database.dart';
import '../database/write_queue.dart';
import '../sync/sync_change_log.dart';
import 'plan_repository.dart';

/// [PlanRepository] 的 SQLite 实现（启动加载 + 写穿透）。
///
/// 计划上的标签关联也跟着计划一起读写（`plan_tags`），与计时项的
/// `task_tags` 完全独立——两套标签不互通。
class SqlitePlanRepository implements PlanRepository {
  SqlitePlanRepository._(this._database, this._plans);

  static Future<SqlitePlanRepository> load(FocusFlowDatabase database) async {
    final List<Map<String, Object?>> rows = await _query(database);
    final Map<String, List<String>> links = await _loadLinks(database);
    final List<PlanEntry> plans = <PlanEntry>[];
    for (final Map<String, Object?> row in rows) {
      final PlanEntry? plan = _fromRow(row);
      if (plan != null) {
        plans.add(plan.copyWith(tagIds: links[plan.id] ?? const <String>[]));
      }
    }
    return SqlitePlanRepository._(database, plans);
  }

  static Future<Map<String, List<String>>> _loadLinks(
    FocusFlowDatabase database,
  ) async {
    final Map<String, List<String>> links = <String, List<String>>{};
    for (final Map<String, Object?> row in await database.db.query(
      'plan_tags',
    )) {
      final Object? planId = row['plan_id'];
      final Object? tagId = row['tag_id'];
      if (planId is String && tagId is String) {
        links.putIfAbsent(planId, () => <String>[]).add(tagId);
      }
    }
    return links;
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
      await _writeLinks(txn, plan);
      await SyncChangeLog.upsert(
        txn,
        entity: 'plans',
        id: plan.id,
        payload: plan.toJson(),
      );
    }));
  }

  @override
  bool insertIfAbsent(PlanEntry plan) {
    // 先看内存镜像：同一个系列的同一天只允许一行。
    // 数据库那边还有唯一索引兜底，两道保险防「重复生成」插重。
    for (final PlanEntry existing in _plans) {
      if (existing.id == plan.id) {
        return false;
      }
      if (plan.seriesId != null &&
          existing.seriesId == plan.seriesId &&
          existing.occurrenceKey == plan.occurrenceKey) {
        return false;
      }
    }
    _plans.add(plan);
    _writes.add(() async {
      await _database.db.transaction((Transaction txn) async {
        final int id = await txn.insert(
          'plans',
          _toRow(plan),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (id == 0) {
          // 唯一索引挡住了：说明库里已经有这一期，镜像与库不一致，
          // 以库为准（下次 reload 会对齐），这里不写同步日志。
          return;
        }
        await _writeLinks(txn, plan);
        await SyncChangeLog.upsert(
          txn,
          entity: 'plans',
          id: plan.id,
          payload: plan.toJson(),
        );
      });
    });
    return true;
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
      await _writeLinks(txn, plan);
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
      await txn.delete('plan_tags', where: 'plan_id = ?', whereArgs: <Object?>[id]);
      await txn.delete('plans', where: 'id = ?', whereArgs: <Object?>[id]);
      await SyncChangeLog.delete(txn, entity: 'plans', id: id);
    }));
    return true;
  }

  /// 重写一条计划的标签关联：先清后插，标签数量很少，不值得做增量对比
  static Future<void> _writeLinks(Transaction txn, PlanEntry plan) async {
    await txn.delete(
      'plan_tags',
      where: 'plan_id = ?',
      whereArgs: <Object?>[plan.id],
    );
    for (final String tagId in plan.tagIds) {
      await txn.insert(
        'plan_tags',
        <String, Object?>{'plan_id': plan.id, 'tag_id': tagId},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }

  @override
  int deleteSeriesOccurrences(String seriesId, {DateTime? from}) {
    final List<PlanEntry> doomed = _plans.where((PlanEntry plan) {
      if (plan.seriesId != seriesId) {
        return false;
      }
      if (from == null) {
        return true;
      }
      return !plan.at.isBefore(from);
    }).toList();
    for (final PlanEntry plan in doomed) {
      delete(plan.id);
    }
    return doomed.length;
  }

  @override
  List<PlanEntry> bySeries(String seriesId) => List<PlanEntry>.unmodifiable(
    _plans.where((PlanEntry plan) => plan.seriesId == seriesId),
  );

  Future<void> flush() => _writes.flush();

  /// 数据被整体替换后重新读一遍内存镜像
  Future<void> reload() async {
    final List<Map<String, Object?>> rows = await _query(_database);
    final Map<String, List<String>> links = await _loadLinks(_database);
    _plans.clear();
    for (final Map<String, Object?> row in rows) {
      final PlanEntry? plan = _fromRow(row);
      if (plan != null) {
        _plans.add(plan.copyWith(tagIds: links[plan.id] ?? const <String>[]));
      }
    }
  }

  /// 在自己的事务里清空并重写（导入备份用，不单独提交）
  Future<void> replaceAllIn(Transaction txn, List<PlanEntry> items) async {
    await txn.delete('plan_tags');
    await txn.delete('plans');
    for (final PlanEntry plan in items) {
      await txn.insert(
        'plans',
        _toRow(plan),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _writeLinks(txn, plan);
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
      // 未归类写空串：quadrant 列是 NOT NULL，空串既满足约束，
      // 又与任何真实象限名都不相等，读回来就是 null。
      'quadrant': plan.quadrant?.name ?? '',
      'is_done': plan.isDone ? 1 : 0,
      'created_at': plan.createdAt.millisecondsSinceEpoch,
      'end_at': plan.endAt?.millisecondsSinceEpoch,
      'all_day': plan.allDay ? 1 : 0,
      'scheduled': plan.scheduled ? 1 : 0,
      'series_id': plan.seriesId,
      'occurrence_key': plan.occurrenceKey,
      'is_exception': plan.isException ? 1 : 0,
      'archived': plan.archived ? 1 : 0,
      'remind_before': plan.remindBeforeMinutes,
      'remind_due': plan.remindDue ? 1 : 0,
      'last_used_at': plan.lastUsedAt?.millisecondsSinceEpoch,
      'updated_at': (plan.updatedAt ?? plan.createdAt).millisecondsSinceEpoch,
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
    final Object? endAt = row['end_at'];
    final Object? remind = row['remind_before'];
    final Object? updatedAt = row['updated_at'];
    final Object? seriesId = row['series_id'];
    final Object? occurrenceKey = row['occurrence_key'];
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
      endAt: endAt is int ? DateTime.fromMillisecondsSinceEpoch(endAt) : null,
      allDay: row['all_day'] == 1,
      scheduled: row['scheduled'] != 0,
      seriesId: seriesId is String && seriesId.isNotEmpty ? seriesId : null,
      occurrenceKey:
          occurrenceKey is String && occurrenceKey.isNotEmpty
          ? occurrenceKey
          : null,
      isException: row['is_exception'] == 1,
      archived: row['archived'] == 1,
      remindBeforeMinutes:
          remind is int && remind >= 0 && remind <= PlanEntry.maxRemindMinutes
          ? remind
          : PlanEntry.remindOff,
      remindDue: row['remind_due'] == 1,
      lastUsedAt: row['last_used_at'] is int
          ? DateTime.fromMillisecondsSinceEpoch(row['last_used_at']! as int)
          : null,
      updatedAt: updatedAt is int && updatedAt > 0
          ? DateTime.fromMillisecondsSinceEpoch(updatedAt)
          : null,
    );
  }

  /// 空串 / 未知值一律读成「未归类」，不替用户选一个象限。
  static Quadrant? _quadrantOf(Object? value) {
    if (value is String) {
      for (final Quadrant quadrant in Quadrant.values) {
        if (quadrant.name == value) {
          return quadrant;
        }
      }
    }
    return null;
  }
}
