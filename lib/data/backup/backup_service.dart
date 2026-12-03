import 'package:sqflite/sqflite.dart';

import '../../app/branding/app_branding.dart';
import '../../features/timer/data/timer_state_store.dart';
import '../../shared/models/focus_session.dart';
import '../../shared/models/inbox_note.dart';
import '../../shared/models/plan_entry.dart';
import '../../shared/models/plan_series.dart';
import '../../shared/models/task_item.dart';
import '../../shared/models/tag.dart';
import '../../shared/models/timer_group.dart';
import '../../shared/models/timer_template.dart';
import '../database/database_schema.dart';
import '../database/focus_flow_database.dart';
import '../database/legacy_migration.dart';
import '../repositories/sqlite_focus_session_repository.dart';
import '../repositories/sqlite_note_repository.dart';
import '../repositories/sqlite_plan_repository.dart';
import '../repositories/sqlite_plan_series_repository.dart';
import '../repositories/sqlite_tag_repository.dart';
import '../repositories/sqlite_task_repository.dart';
import '../repositories/sqlite_timer_group_repository.dart';
import '../repositories/sqlite_timer_template_repository.dart';
import '../sync/sync_change_log.dart';
import 'backup_format.dart';

/// 数据管理（导出 / 导入 / 清除）的唯一入口。
///
/// 三条硬规则：
/// 1. **只碰业务数据**：外观偏好存在 SharedPreferences，清除数据时原样保留；
///    导入时才按备份里的偏好覆盖（见 `AppearanceBackup`）。
/// 2. **表结构与版本不动**：清除只 DELETE 行，不删表、不重建库，
///    迁移标记与播种标记也保留——否则重启会把示例数据又写回来。
/// 3. **导入是一个事务**：先 flush 掉待写入队列，整份数据要么全换、
///    要么一点都不动；失败时内存镜像重新从库里读，界面不会停在半截状态。
///
/// 依赖一律由 `main()` 注入，页面层拿不到这里的任何东西（只经过 AppState）。
class BackupService {
  const BackupService({
    required this.database,
    required this.tasks,
    required this.plans,
    required this.notes,
    required this.groups,
    required this.sessions,
    required this.timerStore,
    this.tags,
    this.templates,
    this.series,
  });

  final FocusFlowDatabase database;
  final SqliteTaskRepository tasks;
  final SqlitePlanRepository plans;
  final SqliteNoteRepository notes;
  final SqliteTimerGroupRepository groups;
  final SqliteFocusSessionRepository sessions;
  final TimerStateStore timerStore;

  /// V1.1.0 新增的三块。给成可选是为了让旧测试与「只有基础数据」的
  /// 调用方不用改；正式启动时 `main()` 一定会传。
  final SqliteTagRepository? tags;
  final SqliteTimerTemplateRepository? templates;
  final SqlitePlanSeriesRepository? series;

  /// 读当前活动计时（设置页导出时用来判断有没有「正在跑」的计时）
  Future<Map<String, Object?>?> readActiveTimer() => timerStore.read();


  /// 攒一份备份。
  ///
  /// [activeTimer] 由调用方从计时控制器拿（导出时它会先被冻结成暂停态），
  /// 传 null 表示备份里不带活动计时。
  Future<BackupDocument> build({
    Map<String, Object?>? activeTimer,
    Map<String, Object?> preferences = const <String, Object?>{},
    DateTime? now,
  }) async {
    // 先把排队的写入落盘：备份读的是内存镜像，但落盘能让「导出后立刻崩溃」
    // 也不会出现「备份里有、库里没有」的错觉。
    await _flushAll();
    return BackupDocument(
      formatVersion: BackupCodec.formatVersion,
      schemaVersion: kDatabaseVersion,
      appVersion: AppBranding.fullVersion,
      exportedAt: now ?? DateTime.now(),
      tasks: tasks.readAll(),
      plans: plans.readAll(),
      notes: notes.readAll(),
      groups: groups.readAll(),
      sessions: sessions.readAll(),
      tags: tags?.readAllScopes() ?? const <Tag>[],
      templates: templates?.readAll() ?? const <TimerTemplate>[],
      series: series?.readAll() ?? const <PlanSeries>[],
      skippedOccurrences: <String, Set<String>>{
        if (series != null)
          for (final PlanSeries item in series!.readAll())
            if (series!.skippedKeys(item.id).isNotEmpty)
              item.id: series!.skippedKeys(item.id),
      },
      preferences: preferences,
      timer: activeTimer,
    );
  }

  /// 整体替换成备份里的数据。
  ///
  /// 调用前必须已经通过 [BackupCodec.decode] 的校验：这里只管搬运，不再做业务校验。
  /// 抛异常时数据库事务自动回滚，随后把内存镜像重读一遍，保证内存与库一致。
  Future<void> apply(BackupDocument document) async {
    await _flushAll();
    final List<Map<String, Object?>> previousSync = await database.db.query(
      'sync_entities',
    );
    try {
      await database.db.transaction((Transaction txn) async {
        // 顺序：被引用的表先写（标签 → 任务 → 计时集；系列 → 计划），删的时候反过来
        final SqliteTagRepository? tagRepo = tags;
        if (tagRepo != null) {
          await tagRepo.replaceAllIn(txn, document.tags);
        }
        await tasks.replaceAllIn(txn, document.tasks);
        await groups.replaceAllIn(txn, document.groups);
        final SqlitePlanSeriesRepository? seriesRepo = series;
        if (seriesRepo != null) {
          await seriesRepo.replaceAllIn(
            txn,
            document.series,
            skipped: document.skippedOccurrences,
          );
        }
        await plans.replaceAllIn(txn, document.plans);
        await notes.replaceAllIn(txn, document.notes);
        await sessions.replaceAllIn(txn, document.sessions);
        final SqliteTimerTemplateRepository? templateRepo = templates;
        if (templateRepo != null) {
          await templateRepo.replaceAllIn(txn, document.templates);
        }

        // 整体替换中消失的旧记录保留为墓碑，避免下次同步又把它们带回来。
        final Set<String> importedKeys = <String>{
          for (final TaskItem e in document.tasks) 'tasks:${e.id}',
          for (final PlanEntry e in document.plans) 'plans:${e.id}',
          for (final InboxNote e in document.notes) 'notes:${e.id}',
          for (final TimerGroup e in document.groups) 'groups:${e.id}',
          for (final FocusSession e in document.sessions) 'sessions:${e.id}',
        };
        for (final Map<String, Object?> old in previousSync) {
          final String key = '${old['entity']}:${old['id']}';
          if (importedKeys.contains(key)) continue;
          await txn.insert('sync_entities', <String, Object?>{
            'entity': old['entity'],
            'id': old['id'],
            'rev': (old['rev'] as int? ?? 0) + 1,
            'updated_at': DateTime.now().millisecondsSinceEpoch,
            'deleted': 1,
            'origin': SyncChangeLog.deviceId,
            'payload': null,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }

        // 迁移与播种标记：导入完成后既不该再迁移旧偏好，也不该再塞示例数据。
        // 只更新值，不删 key。
        await txn.insert(
          'app_kv',
          <String, Object?>{
            'key': DatabaseKeys.legacyMigrated,
            'value': LegacyDataMigration.markerValue,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await txn.insert(
          'app_kv',
          <String, Object?>{
            'key': DatabaseKeys.seeded,
            'value': '1',
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      });
    } catch (_) {
      // 事务已回滚：把内存镜像拉回库里的真实状态，避免界面显示导入了一半的数据
      await _reloadAll();
      rethrow;
    }

    // 活动计时：备份里没有就清掉，有就按暂停态恢复（不接着跑）
    final Map<String, Object?>? timer = document.timer;
    if (timer == null) {
      await timerStore.clear();
    } else {
      await timerStore.write(_asPaused(timer));
    }
    await _reloadAll();
  }

  /// 清除全部业务数据（保留外观偏好、表结构、迁移与播种标记）。
  Future<void> clearAll() async {
    await _flushAll();
    await database.db.transaction((Transaction txn) async {
      // 清空本地不等于清空远端：把所有已知实体转成墓碑，用户下次主动同步
      // 时再把删除传播出去，绝不自动拉取覆盖刚清空的数据。
      final List<Map<String, Object?>> rows = await txn.query('sync_entities');
      for (final Map<String, Object?> row in rows) {
        await txn.update(
          'sync_entities',
          <String, Object?>{
            'rev': (row['rev'] as int? ?? 0) + 1,
            'updated_at': DateTime.now().millisecondsSinceEpoch,
            'deleted': 1,
            'origin': SyncChangeLog.deviceId,
            'payload': null,
          },
          where: 'entity = ? AND id = ?',
          whereArgs: <Object?>[row['entity'], row['id']],
        );
      }
      // 子表先删，父表后删（外键约束已开）
      await txn.delete('task_timer_configs');
      await txn.delete('timer_group_items');
      await txn.delete('task_tags');
      await txn.delete('tasks');
      await txn.delete('timer_groups');
      await txn.delete('plan_exceptions');
      await txn.delete('plan_series');
      await txn.delete('plans');
      await txn.delete('inbox_notes');
      await txn.delete('focus_sessions');
      await txn.delete('tags');
      await txn.delete('timer_templates');
    });
    // 活动计时也是「当前数据」，一起清掉；app_kv 里的迁移 / 播种标记保持不动
    await timerStore.clear();
    await _reloadAll();
  }

  /// 各仓储清空后能读到多少行（清除数据后的自检与测试用）
  Future<Map<String, int>> counts() async {
    return <String, int>{
      'tasks': await database.countRows('tasks'),
      'plans': await database.countRows('plans'),
      'notes': await database.countRows('inbox_notes'),
      'groups': await database.countRows('timer_groups'),
      'sessions': await database.countRows('focus_sessions'),
      'tags': await database.countRows('tags'),
      'templates': await database.countRows('timer_templates'),
      'series': await database.countRows('plan_series'),
    };
  }

  Future<void> _flushAll() async {
    await Future.wait(<Future<void>>[
      tasks.flush(),
      plans.flush(),
      notes.flush(),
      groups.flush(),
      sessions.flush(),
      if (tags != null) tags!.flush(),
      if (templates != null) templates!.flush(),
      if (series != null) series!.flush(),
    ]);
  }

  Future<void> _reloadAll() async {
    await tasks.reload();
    await plans.reload();
    await notes.reload();
    await groups.reload();
    await sessions.reload();
    await tags?.reload();
    await templates?.reload();
    await series?.reload();
  }

  /// 把一份计时状态冻结成暂停态。
  ///
  /// 备份里绝不能留着「running + 半小时前的 startedAt」：那样的状态恢复到
  /// 另一台设备上，会把中间空白的时间也算成专注。写备份时计时控制器已经
  /// 先冻过一次（见 `TimerController.exportPausedSnapshot`），这里在导入侧
  /// 再兜一次——备份文件是可以被手改的。
  static Map<String, Object?> _asPaused(Map<String, Object?> state) {
    final Map<String, Object?> copy = Map<String, Object?>.of(state);
    copy['status'] = 'paused';
    copy['startedAt'] = null;
    return copy;
  }
}
