import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../shared/models/inbox_note.dart';
import '../../shared/models/plan_entry.dart';
import '../../shared/models/task_item.dart';
import '../../shared/models/timer_group.dart';
import '../storage/json_store.dart';
import 'focus_flow_database.dart';

/// 旧版 SharedPreferences 数据迁移到 SQLite 的结果。
class LegacyMigrationReport {
  const LegacyMigrationReport({
    required this.ran,
    required this.failed,
    this.tasks = 0,
    this.plans = 0,
    this.notes = 0,
    this.groups = 0,
    this.activeTimer = false,
    this.error,
  });

  /// 这次启动是否真的执行了迁移
  final bool ran;

  /// 迁移是否失败（失败时旧数据原样保留，应用可以回落到旧存储继续用）
  final bool failed;

  final int tasks;
  final int plans;
  final int notes;
  final int groups;
  final bool activeTimer;
  final Object? error;

  static const LegacyMigrationReport skipped = LegacyMigrationReport(
    ran: false,
    failed: false,
  );

  String describe() {
    if (failed) {
      return '迁移失败：$error';
    }
    if (!ran) {
      return '无需迁移';
    }
    return '迁移完成：计时项 $tasks、计划 $plans、收集箱 $notes、计时集 $groups';
  }
}

/// 把 V0.4.0 存在 SharedPreferences 里的业务数据搬进 SQLite。
///
/// 安全规则（对应任务书 3.5）：
/// 1. 整个迁移在一个事务里完成，任何一步失败就整体回滚，**不动**原始 JSON；
/// 2. 写入用 `INSERT OR IGNORE` + 逐条校验，重复执行不会插重；
/// 3. 只有「每条 id 都能在库里查到」才写入完成标记，第二次启动直接跳过；
/// 4. 旧 JSON 不删除，至少保留一个版本的观察期。
class LegacyDataMigration {
  const LegacyDataMigration._();

  /// 当前迁移版本标记。数据结构有变化时才需要改。
  static const String markerValue = '2';

  /// 执行迁移（幂等）。
  static Future<LegacyMigrationReport> run(
    FocusFlowDatabase database, {
    Future<SharedPreferences>? preferences,
  }) async {
    final String? marker = await database.readValue(
      DatabaseKeys.legacyMigrated,
    );
    if (marker == markerValue) {
      return LegacyMigrationReport.skipped;
    }

    final SharedPreferences prefs;
    try {
      prefs = await (preferences ?? SharedPreferences.getInstance());
    } catch (_) {
      // 读不到旧存储就当没有旧数据，直接标记完成，避免每次启动重试
      await database.writeValue(DatabaseKeys.legacyMigrated, markerValue);
      return LegacyMigrationReport.skipped;
    }

    final List<TaskItem> tasks = _parseList(prefs, StorageKeys.tasks, TaskItem.fromJson);
    final List<PlanEntry> plans = _parseList(prefs, StorageKeys.plans, PlanEntry.fromJson);
    final List<InboxNote> notes = _parseList(prefs, StorageKeys.notes, InboxNote.fromJson);
    final List<TimerGroup> groups = _parseList(
      prefs,
      StorageKeys.taskGroups,
      TimerGroup.fromJson,
    );
    final bool hasActiveTimer = prefs.getString(StorageKeys.activeTimer) != null;

    if (tasks.isEmpty &&
        plans.isEmpty &&
        notes.isEmpty &&
        groups.isEmpty &&
        !hasActiveTimer) {
      // 全新安装：没有旧数据可搬，直接写标记
      await database.writeValue(DatabaseKeys.legacyMigrated, markerValue);
      return LegacyMigrationReport.skipped;
    }

    try {
      await database.db.transaction((Transaction txn) async {
        for (int i = 0; i < tasks.length; i++) {
          await _insertTask(txn, tasks[i], i);
        }
        for (final PlanEntry plan in plans) {
          await txn.insert(
            'plans',
            <String, Object?>{
              'id': plan.id,
              'title': plan.title,
              'at': plan.at.millisecondsSinceEpoch,
              'note': plan.note,
              'quadrant': plan.quadrant?.name ?? '',
              'is_done': plan.isDone ? 1 : 0,
              'created_at': plan.createdAt.millisecondsSinceEpoch,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        for (final InboxNote note in notes) {
          await txn.insert(
            'inbox_notes',
            <String, Object?>{
              'id': note.id,
              'content': note.content,
              'created_at': note.createdAt.millisecondsSinceEpoch,
              'category': note.category,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        for (final TimerGroup group in groups) {
          await txn.insert(
            'timer_groups',
            <String, Object?>{
              'id': group.id,
              'title': group.title,
              'created_at': group.createdAt.millisecondsSinceEpoch,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          for (int i = 0; i < group.taskIds.length; i++) {
            await txn.insert(
              'timer_group_items',
              <String, Object?>{
                'group_id': group.id,
                'task_id': group.taskIds[i],
                'position': i,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        }

        // 校验：每一条都必须在库里查得到，才认为迁移成功
        await _verify(txn, tasks, plans, notes, groups);

        // 活动计时状态：整体搬过去，键名不变
        final String? activeTimer = prefs.getString(StorageKeys.activeTimer);
        if (activeTimer != null && activeTimer.isNotEmpty) {
          await txn.insert('app_kv', <String, Object?>{
            'key': DatabaseKeys.activeTimer,
            'value': activeTimer,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }

        // 标记写在同一个事务里：回滚时标记一起消失，下次启动重试
        await txn.insert('app_kv', <String, Object?>{
          'key': DatabaseKeys.legacyMigrated,
          'value': markerValue,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      });
    } catch (error) {
      return LegacyMigrationReport(
        ran: true,
        failed: true,
        error: error,
      );
    }

    return LegacyMigrationReport(
      ran: true,
      failed: false,
      tasks: tasks.length,
      plans: plans.length,
      notes: notes.length,
      groups: groups.length,
      activeTimer: hasActiveTimer,
    );
  }

  static Future<void> _insertTask(
    Transaction txn,
    TaskItem task,
    int sortOrder,
  ) async {
    await txn.insert(
      'tasks',
      <String, Object?>{
        'id': task.id,
        'title': task.title,
        'created_at': task.createdAt.millisecondsSinceEpoch,
        'quadrant': task.quadrant.name,
        'tag': task.tag,
        'is_done': task.isDone ? 1 : 0,
        'sort_order': sortOrder,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await txn.insert(
      'task_timer_configs',
      <String, Object?>{
        'task_id': task.id,
        'mode': task.timerConfig.mode.storageValue,
        'countdown_minutes': task.timerConfig.countdownMinutes,
        'focus_minutes': task.timerConfig.focusMinutes,
        'short_break_minutes': task.timerConfig.shortBreakMinutes,
        'long_break_minutes': task.timerConfig.longBreakMinutes,
        'long_break_interval': task.timerConfig.longBreakInterval,
        'target_focus_rounds': task.timerConfig.targetFocusRounds,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  static Future<void> _verify(
    Transaction txn,
    List<TaskItem> tasks,
    List<PlanEntry> plans,
    List<InboxNote> notes,
    List<TimerGroup> groups,
  ) async {
    await _ensureAllPresent(txn, 'tasks', tasks.map((TaskItem t) => t.id));
    await _ensureAllPresent(txn, 'plans', plans.map((PlanEntry p) => p.id));
    await _ensureAllPresent(txn, 'inbox_notes', notes.map((InboxNote n) => n.id));
    await _ensureAllPresent(txn, 'timer_groups', groups.map((TimerGroup g) => g.id));
  }

  static Future<void> _ensureAllPresent(
    Transaction txn,
    String table,
    Iterable<String> ids,
  ) async {
    for (final String id in ids) {
      final List<Map<String, Object?>> rows = await txn.query(
        table,
        columns: <String>['id'],
        where: 'id = ?',
        whereArgs: <Object?>[id],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('迁移校验失败：$table / $id 未写入');
      }
    }
  }

  /// 读一个 JSON 列表并逐条解析；损坏的条目单独跳过。
  static List<T> _parseList<T>(
    SharedPreferences prefs,
    String key,
    T? Function(Object? json) decode,
  ) {
    final String? raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) {
      return <T>[];
    }
    try {
      final Object? decoded = jsonDecode(raw);
      final Object? items = decoded is Map ? decoded['items'] : decoded;
      if (items is! List) {
        return <T>[];
      }
      final List<T> result = <T>[];
      for (final Object? item in items) {
        final T? value = decode(item);
        if (value != null) {
          result.add(value);
        }
      }
      return result;
    } catch (_) {
      // 整份 JSON 坏了：这一类数据跳过，其余照常迁移
      return <T>[];
    }
  }
}
