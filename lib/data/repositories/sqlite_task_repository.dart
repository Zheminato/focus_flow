import 'package:sqflite/sqflite.dart';

import '../../features/timer/domain/timer_mode.dart';
import '../../shared/models/quadrant.dart';
import '../../shared/models/task_item.dart';
import '../../shared/models/task_timer_config.dart';
import '../database/focus_flow_database.dart';
import '../database/write_queue.dart';
import '../sync/sync_change_log.dart';
import 'task_repository.dart';

/// [TaskRepository] 的 SQLite 实现。
///
/// 读写模型：启动时把整张表读进内存镜像，读操作走镜像（同步、快），
/// 写操作先改镜像再串行落库（写穿透）。这样 UI 层与 V0.4.0 完全一致，
/// 而数据是真真切切存在 SQLite 的两张表里。
///
/// 标签关联也跟着任务一起读写（`task_tags`），
/// 保证「任务改了标签」只有一条写入路径。
class SqliteTaskRepository implements TaskRepository {
  SqliteTaskRepository._(this._database, this._tasks, this._nextOrder);

  /// 从数据库装配
  static Future<SqliteTaskRepository> load(FocusFlowDatabase database) async {
    final List<Map<String, Object?>> rows = await _query(database);
    final Map<String, List<String>> links = await _loadLinks(database);
    final List<TaskItem> tasks = <TaskItem>[];
    int maxOrder = -1;
    for (final Map<String, Object?> row in rows) {
      final TaskItem? task = _fromRow(row);
      if (task == null) {
        // 单条数据坏了就跳过，不影响其余计时项
        continue;
      }
      tasks.add(task.copyWith(tagIds: links[task.id] ?? const <String>[]));
      final Object? order = row['sort_order'];
      if (order is int && order > maxOrder) {
        maxOrder = order;
      }
    }
    return SqliteTaskRepository._(database, tasks, maxOrder + 1);
  }

  static Future<Map<String, List<String>>> _loadLinks(
    FocusFlowDatabase database,
  ) async {
    final Map<String, List<String>> links = <String, List<String>>{};
    for (final Map<String, Object?> row in await database.db.query('task_tags')) {
      final Object? taskId = row['task_id'];
      final Object? tagId = row['tag_id'];
      if (taskId is String && tagId is String) {
        links.putIfAbsent(taskId, () => <String>[]).add(tagId);
      }
    }
    return links;
  }

  static Future<List<Map<String, Object?>>> _query(
    FocusFlowDatabase database,
  ) {
    return database.db.rawQuery('''
      SELECT t.id, t.title, t.created_at, t.quadrant, t.tag, t.is_done, t.sort_order,
             t.archived, t.last_used_at,
             c.mode, c.countdown_minutes, c.focus_minutes, c.short_break_minutes,
             c.long_break_minutes, c.long_break_interval, c.target_focus_rounds
      FROM tasks t
      LEFT JOIN task_timer_configs c ON c.task_id = t.id
      ORDER BY t.sort_order ASC
    ''');
  }

  final FocusFlowDatabase _database;
  final List<TaskItem> _tasks;
  final WriteQueue _writes = WriteQueue();

  /// 下一条记录的排序号：新建的永远排在最后（AppState 读取时再倒序）
  int _nextOrder;

  @override
  List<TaskItem> readAll() => List<TaskItem>.unmodifiable(_tasks);

  @override
  TaskItem? findById(String id) {
    for (final TaskItem task in _tasks) {
      if (task.id == id) {
        return task;
      }
    }
    return null;
  }

  @override
  void insert(TaskItem task) {
    _tasks.add(task);
    final int order = _nextOrder++;
    _writes.add(() async {
      await _database.db.transaction((Transaction txn) async {
        await txn.insert(
          'tasks',
          _toRow(task, order),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await txn.insert(
          'task_timer_configs',
          _configToRow(task),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await _replaceLinks(txn, task);
        await SyncChangeLog.upsert(
          txn,
          entity: 'tasks',
          id: task.id,
          payload: task.toJson(),
        );
      });
    });
  }

  @override
  void update(TaskItem task) {
    final int index = _tasks.indexWhere((TaskItem item) => item.id == task.id);
    if (index == -1) {
      return;
    }
    _tasks[index] = task;
    _writes.add(() async {
      await _database.db.transaction((Transaction txn) async {
        // 顺序号不变：更新只改内容，不改变列表位置
        await txn.update(
          'tasks',
          _toRow(task, null),
          where: 'id = ?',
          whereArgs: <Object?>[task.id],
        );
        await txn.insert(
          'task_timer_configs',
          _configToRow(task),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await _replaceLinks(txn, task);
        await SyncChangeLog.upsert(
          txn,
          entity: 'tasks',
          id: task.id,
          payload: task.toJson(),
        );
      });
    });
  }

  @override
  bool delete(String id) {
    final int index = _tasks.indexWhere((TaskItem item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _tasks.removeAt(index);
    _writes.add(() async {
      await _database.db.transaction((Transaction txn) async {
        await txn.delete('task_tags', where: 'task_id = ?', whereArgs: <Object?>[id]);
        // 计时配置由外键 ON DELETE CASCADE 一起删除（连接已开 PRAGMA foreign_keys）
        await txn.delete('tasks', where: 'id = ?', whereArgs: <Object?>[id]);
        await SyncChangeLog.delete(txn, entity: 'tasks', id: id);
      });
    });
    return true;
  }

  /// 等待写入落地
  Future<void> flush() => _writes.flush();

  /// 数据被整体替换后重新读一遍内存镜像（导入备份、清除数据之后调用）。
  ///
  /// 只重读、不写库：这一层不做数据搬运，真正的替换由
  /// [replaceAllIn] 在调用方的事务里完成。
  Future<void> reload() async {
    final List<Map<String, Object?>> rows = await _query(_database);
    final Map<String, List<String>> links = await _loadLinks(_database);
    _tasks.clear();
    int maxOrder = -1;
    for (final Map<String, Object?> row in rows) {
      final TaskItem? task = _fromRow(row);
      if (task == null) {
        continue;
      }
      _tasks.add(task.copyWith(tagIds: links[task.id] ?? const <String>[]));
      final Object? order = row['sort_order'];
      if (order is int && order > maxOrder) {
        maxOrder = order;
      }
    }
    _nextOrder = maxOrder + 1;
  }

  /// 在自己的事务里清空并重写这几张表（导入备份用，不单独提交）。
  ///
  /// 列表顺序就是备份里的顺序：`sort_order` 按下标重排，
  /// 保证导入后列表样子与备份时一致。
  Future<void> replaceAllIn(Transaction txn, List<TaskItem> items) async {
    await txn.delete('task_tags');
    await txn.delete('task_timer_configs');
    await txn.delete('tasks');
    await SyncChangeLog.reset(txn);
    for (int i = 0; i < items.length; i++) {
      await txn.insert(
        'tasks',
        _toRow(items[i], i),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insert(
        'task_timer_configs',
        _configToRow(items[i]),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _replaceLinks(txn, items[i]);
      await SyncChangeLog.upsert(
        txn,
        entity: 'tasks',
        id: items[i].id,
        payload: items[i].toJson(),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // 行 <-> 模型
  // ---------------------------------------------------------------------------

  static Future<void> _replaceLinks(Transaction txn, TaskItem task) async {
    await txn.delete('task_tags', where: 'task_id = ?', whereArgs: <Object?>[task.id]);
    for (final String tagId in task.tagIds) {
      await txn.insert(
        'task_tags',
        <String, Object?>{'task_id': task.id, 'tag_id': tagId},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  static Map<String, Object?> _toRow(TaskItem task, int? sortOrder) {
    return <String, Object?>{
      'id': task.id,
      'title': task.title,
      'created_at': task.createdAt.millisecondsSinceEpoch,
      'quadrant': task.quadrant.name,
      'tag': task.tag,
      'is_done': task.isDone ? 1 : 0,
      'archived': task.archived ? 1 : 0,
      'last_used_at': task.lastUsedAt?.millisecondsSinceEpoch,
      if (sortOrder case final int order) 'sort_order': order,
    };
  }

  static Map<String, Object?> _configToRow(TaskItem task) {
    final TaskTimerConfig config = task.timerConfig;
    return <String, Object?>{
      'task_id': task.id,
      'mode': config.mode.storageValue,
      'countdown_minutes': config.countdownMinutes,
      'focus_minutes': config.focusMinutes,
      'short_break_minutes': config.shortBreakMinutes,
      'long_break_minutes': config.longBreakMinutes,
      'long_break_interval': config.longBreakInterval,
      'target_focus_rounds': config.targetFocusRounds,
    };
  }

  static TaskItem? _fromRow(Map<String, Object?> row) {
    final Object? id = row['id'];
    final Object? title = row['title'];
    final Object? createdAt = row['created_at'];
    if (id is! String || id.isEmpty || title is! String) {
      return null;
    }
    if (createdAt is! int) {
      return null;
    }
    final Object? lastUsed = row['last_used_at'];
    return TaskItem(
      id: id,
      title: title,
      createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
      quadrant: _quadrantOf(row['quadrant']),
      tag: row['tag'] is String ? row['tag']! as String : '工作',
      isDone: row['is_done'] == 1,
      archived: row['archived'] == 1,
      lastUsedAt:
          lastUsed is int ? DateTime.fromMillisecondsSinceEpoch(lastUsed) : null,
      timerConfig: _configFromRow(row),
    );
  }

  static TaskTimerConfig _configFromRow(Map<String, Object?> row) {
    // 关联查询没命中（配置行丢失）时回落默认正计时，而不是整条丢弃
    final TimerMode? mode = TimerMode.fromStorage(row['mode'] as String?);
    if (mode == null) {
      return const TaskTimerConfig();
    }
    return TaskTimerConfig(
      mode: mode,
      countdownMinutes: _int(row['countdown_minutes'], 25),
      focusMinutes: _int(row['focus_minutes'], 25),
      shortBreakMinutes: _int(row['short_break_minutes'], 5),
      longBreakMinutes: _int(row['long_break_minutes'], 15),
      longBreakInterval: _int(row['long_break_interval'], 4),
      targetFocusRounds: _int(row['target_focus_rounds'], 1),
    ).normalized();
  }

  static int _int(Object? value, int fallback) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return fallback;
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
