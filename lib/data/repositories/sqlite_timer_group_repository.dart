import 'package:sqflite/sqflite.dart';

import '../../shared/models/timer_group.dart';
import '../database/focus_flow_database.dart';
import '../database/write_queue.dart';
import '../sync/sync_change_log.dart';
import 'timer_group_repository.dart';

/// [TimerGroupRepository] 的 SQLite 实现。
///
/// 计时集与成员分两张表：`timer_groups` 存标题，`timer_group_items` 存
/// 「哪个组、哪一项、第几位」。成员顺序就是 `position` 升序。
class SqliteTimerGroupRepository implements TimerGroupRepository {
  SqliteTimerGroupRepository._(this._database, this._groups);

  static Future<SqliteTimerGroupRepository> load(
    FocusFlowDatabase database,
  ) async {
    final List<TimerGroup> groups = await _read(database);
    return SqliteTimerGroupRepository._(database, groups);
  }

  static Future<List<TimerGroup>> _read(FocusFlowDatabase database) async {
    final List<Map<String, Object?>> groupRows = await database.db.query(
      'timer_groups',
      orderBy: 'created_at ASC',
    );
    final List<Map<String, Object?>> itemRows = await database.db.query(
      'timer_group_items',
      orderBy: 'position ASC',
    );

    final Map<String, List<String>> itemsByGroup = <String, List<String>>{};
    for (final Map<String, Object?> row in itemRows) {
      final Object? groupId = row['group_id'];
      final Object? taskId = row['task_id'];
      if (groupId is! String || taskId is! String || taskId.isEmpty) {
        continue;
      }
      itemsByGroup.putIfAbsent(groupId, () => <String>[]).add(taskId);
    }

    final List<TimerGroup> groups = <TimerGroup>[];
    for (final Map<String, Object?> row in groupRows) {
      final Object? id = row['id'];
      final Object? title = row['title'];
      final Object? createdAt = row['created_at'];
      if (id is! String || id.isEmpty || title is! String || createdAt is! int) {
        continue;
      }
      groups.add(
        TimerGroup(
          id: id,
          title: title,
          createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
          taskIds: itemsByGroup[id] ?? const <String>[],
        ),
      );
    }
    return groups;
  }

  final FocusFlowDatabase _database;
  final List<TimerGroup> _groups;
  final WriteQueue _writes = WriteQueue();

  @override
  List<TimerGroup> readAll() => List<TimerGroup>.unmodifiable(_groups);

  @override
  TimerGroup? findById(String id) {
    for (final TimerGroup group in _groups) {
      if (group.id == id) {
        return group;
      }
    }
    return null;
  }

  @override
  void insert(TimerGroup group) {
    _groups.add(group);
    _writes.add(() async {
      await _database.db.transaction((Transaction txn) async {
        await txn.insert(
          'timer_groups',
          _groupRow(group),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await _replaceItems(txn, group);
        await SyncChangeLog.upsert(
          txn,
          entity: 'groups',
          id: group.id,
          payload: group.toJson(),
        );
      });
    });
  }

  @override
  void update(TimerGroup group) {
    final int index = _groups.indexWhere(
      (TimerGroup item) => item.id == group.id,
    );
    if (index == -1) {
      return;
    }
    _groups[index] = group;
    _writes.add(() async {
      await _database.db.transaction((Transaction txn) async {
        await txn.update(
          'timer_groups',
          _groupRow(group),
          where: 'id = ?',
          whereArgs: <Object?>[group.id],
        );
        await _replaceItems(txn, group);
        await SyncChangeLog.upsert(
          txn,
          entity: 'groups',
          id: group.id,
          payload: group.toJson(),
        );
      });
    });
  }

  @override
  bool delete(String id) {
    final int index = _groups.indexWhere((TimerGroup item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _groups.removeAt(index);
    _writes.add(() async {
      await _database.db.transaction((Transaction txn) async {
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
        await SyncChangeLog.delete(txn, entity: 'groups', id: id);
      });
    });
    return true;
  }

  Future<void> flush() => _writes.flush();

  /// 数据被整体替换后重新读一遍内存镜像
  Future<void> reload() async {
    final List<TimerGroup> groups = await _read(_database);
    _groups
      ..clear()
      ..addAll(groups);
  }

  /// 在自己的事务里清空并重写两张表（导入备份用，不单独提交）。
  ///
  /// 成员顺序来自 `groupId` 在备份里的数组顺序；同一项出现多次也照写，
  /// 因为这一版的主键是 `(group_id, position)`。
  Future<void> replaceAllIn(Transaction txn, List<TimerGroup> items) async {
    await txn.delete('timer_group_items');
    await txn.delete('timer_groups');
    for (final TimerGroup group in items) {
      await txn.insert(
        'timer_groups',
        _groupRow(group),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _replaceItems(txn, group);
      await SyncChangeLog.upsert(
        txn,
        entity: 'groups',
        id: group.id,
        payload: group.toJson(),
      );
    }
  }

  static Map<String, Object?> _groupRow(TimerGroup group) {
    return <String, Object?>{
      'id': group.id,
      'title': group.title,
      'created_at': group.createdAt.millisecondsSinceEpoch,
    };
  }

  /// 成员整体重写：顺序调整比逐条 diff 简单且不会漏。
  static Future<void> _replaceItems(Transaction txn, TimerGroup group) async {
    await txn.delete(
      'timer_group_items',
      where: 'group_id = ?',
      whereArgs: <Object?>[group.id],
    );
    for (int i = 0; i < group.taskIds.length; i++) {
      await txn.insert(
        'timer_group_items',
        <String, Object?>{
          'group_id': group.id,
          'task_id': group.taskIds[i],
          'position': i,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }
}
