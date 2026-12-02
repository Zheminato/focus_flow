import 'package:sqflite/sqflite.dart';

import '../../features/timer/domain/timer_mode.dart';
import '../../shared/models/focus_session.dart';
import '../database/focus_flow_database.dart';
import '../database/write_queue.dart';
import '../sync/sync_change_log.dart';
import 'focus_session_repository.dart';

/// [FocusSessionRepository] 的 SQLite 实现。
///
/// 幂等靠两点：
/// 1. `id` 是主键，写入用 `INSERT OR IGNORE`，同一段专注重复结算不会多一条；
/// 2. 内存镜像写入前也按 id 去重，界面立刻读到的结果与库里一致。
class SqliteFocusSessionRepository implements FocusSessionRepository {
  SqliteFocusSessionRepository._(this._database, this._sessions);

  static Future<SqliteFocusSessionRepository> load(
    FocusFlowDatabase database,
  ) async {
    final List<FocusSession> sessions = await _read(database);
    return SqliteFocusSessionRepository._(database, sessions);
  }

  static Future<List<FocusSession>> _read(FocusFlowDatabase database) async {
    final List<Map<String, Object?>> rows = await database.db.query(
      'focus_sessions',
      orderBy: 'started_at DESC',
    );
    final List<FocusSession> sessions = <FocusSession>[];
    for (final Map<String, Object?> row in rows) {
      final FocusSession? session = _fromRow(row);
      if (session != null) {
        sessions.add(session);
      }
    }
    return sessions;
  }

  final FocusFlowDatabase _database;
  final List<FocusSession> _sessions;
  final WriteQueue _writes = WriteQueue();

  @override
  List<FocusSession> readAll() => List<FocusSession>.unmodifiable(_sessions);

  @override
  void insert(FocusSession session) {
    if (exists(session.id)) {
      return;
    }
    _sessions.insert(0, session);
    _writes.add(() => _database.db.transaction((Transaction txn) async {
      await txn.insert(
        'focus_sessions',
        _toRow(session),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      await SyncChangeLog.upsert(
        txn,
        entity: 'sessions',
        id: session.id,
        payload: session.toJson(),
      );
    }));
  }

  @override
  bool exists(String id) => _sessions.any((FocusSession s) => s.id == id);

  Future<void> flush() => _writes.flush();

  /// 数据被整体替换后重新读一遍内存镜像
  Future<void> reload() async {
    final List<FocusSession> sessions = await _read(_database);
    _sessions
      ..clear()
      ..addAll(sessions);
  }

  /// 在自己的事务里清空并重写（导入备份用，不单独提交）。
  ///
  /// 历史记录只追加不覆盖，但导入是「整体替换」，
  /// 所以这里连 id 冲突都不需要处理：表是空的。
  Future<void> replaceAllIn(
    Transaction txn,
    List<FocusSession> items,
  ) async {
    await txn.delete('focus_sessions');
    for (final FocusSession session in items) {
      await txn.insert(
        'focus_sessions',
        _toRow(session),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await SyncChangeLog.upsert(
        txn,
        entity: 'sessions',
        id: session.id,
        payload: session.toJson(),
      );
    }
  }

  static Map<String, Object?> _toRow(FocusSession session) {
    return <String, Object?>{
      'id': session.id,
      'task_id': session.taskId,
      'task_title_snapshot': session.taskTitleSnapshot,
      'timer_mode': session.mode.storageValue,
      'started_at': session.startedAt.millisecondsSinceEpoch,
      'ended_at': session.endedAt.millisecondsSinceEpoch,
      'actual_focus_seconds': session.actualFocusSeconds,
      'target_seconds': session.targetSeconds,
      'completed': session.isCompleted ? 1 : 0,
      'completion_reason': session.completionReason.storageValue,
      'pomodoro_completed_rounds': session.pomodoroCompletedRounds,
      'group_id': session.groupId,
      'created_at': session.createdAt.millisecondsSinceEpoch,
    };
  }

  static FocusSession? _fromRow(Map<String, Object?> row) {
    final Object? id = row['id'];
    final Object? title = row['task_title_snapshot'];
    final Object? startedAt = row['started_at'];
    final Object? endedAt = row['ended_at'];
    final Object? actual = row['actual_focus_seconds'];
    if (id is! String || id.isEmpty || title is! String) {
      return null;
    }
    if (startedAt is! int || endedAt is! int || actual is! int) {
      return null;
    }
    final TimerMode? mode = TimerMode.fromStorage(row['timer_mode'] as String?);
    if (mode == null) {
      return null;
    }
    final Object? createdAt = row['created_at'];
    final Object? taskId = row['task_id'];
    final Object? groupId = row['group_id'];
    return FocusSession(
      id: id,
      taskId: taskId is String && taskId.isNotEmpty ? taskId : null,
      taskTitleSnapshot: title,
      mode: mode,
      startedAt: DateTime.fromMillisecondsSinceEpoch(startedAt),
      endedAt: DateTime.fromMillisecondsSinceEpoch(endedAt),
      actualFocusSeconds: actual,
      targetSeconds: _int(row['target_seconds']),
      completionReason: FocusEndReason.fromStorage(
        row['completion_reason'] as String?,
      ),
      pomodoroCompletedRounds: _int(row['pomodoro_completed_rounds']),
      groupId: groupId is String && groupId.isNotEmpty ? groupId : null,
      createdAt: createdAt is int
          ? DateTime.fromMillisecondsSinceEpoch(createdAt)
          : DateTime.fromMillisecondsSinceEpoch(endedAt),
    );
  }

  static int _int(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return 0;
  }
}
