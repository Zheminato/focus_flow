import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:focus_flow/data/database/database_schema.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/database/legacy_migration.dart';
import 'package:focus_flow/data/repositories/sqlite_task_repository.dart';
import 'package:focus_flow/data/storage/json_store.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:focus_flow/shared/models/task_timer_config.dart';
import 'package:focus_flow/shared/models/timer_group.dart';

/// V0.4.0（SharedPreferences JSON）→ V0.5.0（SQLite）的迁移。
///
/// 这一组测试守的是「升级不丢数据」：任何一条真实用户数据丢了，
/// 都是无法用代码修复的事故。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  late FocusFlowDatabase database;

  setUp(() async {
    database = await FocusFlowDatabase.openInMemory(factory: databaseFactoryFfi);
  });

  tearDown(() async {
    await database.close();
  });

  TaskItem task(String id, String title, {bool isDone = false}) {
    return TaskItem(
      id: id,
      title: title,
      createdAt: DateTime(2026, 11, 20, 9),
      tag: '工作',
      isDone: isDone,
      timerConfig: const TaskTimerConfig(
        mode: TimerMode.countdown,
        countdownMinutes: 45,
      ),
    );
  }

  /// 造一份 V0.4.0 的 SharedPreferences 数据
  void seedLegacyPrefs() {
    SharedPreferences.setMockInitialValues(<String, Object>{
      StorageKeys.tasks: jsonEncode(<String, Object?>{
        'items': <Object?>[
          task('t1', '读完第三章').toJson(),
          task('t2', '写周报', isDone: true).toJson(),
        ],
      }),
      StorageKeys.taskGroups: jsonEncode(<String, Object?>{
        'items': <Object?>[
          TimerGroup(
            id: 'g1',
            title: '晨间流程',
            taskIds: <String>['t1', 't2'],
            createdAt: DateTime(2026, 11, 20),
          ).toJson(),
        ],
      }),
      StorageKeys.activeTimer: '{"mode":"countdown","status":"running"}',
      StorageKeys.dataVersion: '2',
    });
  }

  Future<LegacyMigrationReport> migrate() async {
    return LegacyDataMigration.run(
      database,
      preferences: SharedPreferences.getInstance(),
    );
  }

  test('全新安装：没有旧数据，只写标记', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final LegacyMigrationReport report = await migrate();

    expect(report.ran, isFalse);
    expect(report.failed, isFalse);
    expect(
      await database.readValue(DatabaseKeys.legacyMigrated),
      LegacyDataMigration.markerValue,
    );
  });

  test('有旧数据：全量搬进 SQLite，标记同时写好', () async {
    seedLegacyPrefs();
    final LegacyMigrationReport report = await migrate();

    expect(report.ran, isTrue);
    expect(report.failed, isFalse);
    expect(report.tasks, 2);
    expect(report.groups, 1);
    expect(report.activeTimer, isTrue);
    expect(report.describe(), contains('计时项 2'));

    expect(await database.countRows('tasks'), 2);
    expect(await database.countRows('task_timer_configs'), 2);
    expect(await database.countRows('timer_groups'), 1);
    expect(await database.countRows('timer_group_items'), 2);
    expect(
      await database.readValue(DatabaseKeys.legacyMigrated),
      LegacyDataMigration.markerValue,
    );
    // 活动计时状态原样搬过去，键名换成数据库用的那个
    expect(await database.readValue(DatabaseKeys.activeTimer), isNotNull);
  });

  test('迁移后的顺序、完成状态、计时配置都不变', () async {
    seedLegacyPrefs();
    await migrate();

    final SqliteTaskRepository repo = await SqliteTaskRepository.load(database);
    expect(repo.readAll().map((TaskItem t) => t.id).toList(), <String>['t1', 't2']);
    expect(repo.findById('t2')!.isDone, isTrue);
    expect(repo.findById('t1')!.timerConfig.mode, TimerMode.countdown);
    expect(repo.findById('t1')!.timerConfig.countdownMinutes, 45);
  });

  test('第二次启动直接跳过，不会重复插入', () async {
    seedLegacyPrefs();
    await migrate();
    final LegacyMigrationReport second = await migrate();

    expect(second.ran, isFalse);
    expect(await database.countRows('tasks'), 2, reason: '不能变成 4 条');
    expect(await database.countRows('timer_group_items'), 2);
  });

  test('旧 JSON 保留，不在迁移里删除', () async {
    seedLegacyPrefs();
    await migrate();

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(StorageKeys.tasks), isNotNull,
        reason: '旧数据至少保留一个版本的观察期');
  });

  test('某一类 JSON 损坏时跳过它，其余照常迁移', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      StorageKeys.tasks: '{ 这不是合法 JSON',
      StorageKeys.taskGroups: jsonEncode(<String, Object?>{
        'items': <Object?>[
          TimerGroup(
            id: 'g1',
            title: '晨间流程',
            taskIds: <String>['t1'],
            createdAt: DateTime(2026, 11, 20),
          ).toJson(),
        ],
      }),
    });

    final LegacyMigrationReport report = await migrate();
    expect(report.failed, isFalse);
    expect(report.tasks, 0);
    expect(report.groups, 1);
    expect(await database.countRows('tasks'), 0);
    expect(await database.countRows('timer_groups'), 1);
  });

  test('列表里个别条目坏掉时只跳过那一条', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      StorageKeys.tasks: jsonEncode(<String, Object?>{
        'items': <Object?>[
          task('t1', '正常的').toJson(),
          <String, Object?>{'id': 'bad', 'title': '缺时间'},
          'even-worse',
        ],
      }),
    });

    final LegacyMigrationReport report = await migrate();
    expect(report.tasks, 1);
    expect(await database.countRows('tasks'), 1);
  });

  test('迁移失败时不写标记、不清空旧数据，下次启动能重试成功', () async {
    seedLegacyPrefs();

    // 制造一次写入失败：把目标表删掉（模拟数据库被外部破坏）
    await database.db.execute('DROP TABLE task_timer_configs');

    final LegacyMigrationReport failed = await migrate();
    expect(failed.ran, isTrue);
    expect(failed.failed, isTrue);
    expect(failed.describe(), contains('迁移失败'));
    expect(
      await database.readValue(DatabaseKeys.legacyMigrated),
      isNull,
      reason: '标记必须和写入在同一个事务里，回滚后一起消失',
    );
    expect(await database.countRows('tasks'), 0, reason: '不能留下半条数据');

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(StorageKeys.tasks), isNotNull);

    // 修复之后重试：这一次应该成功
    await FocusFlowDatabase.ensureSchema(database.db);
    final LegacyMigrationReport retried = await migrate();
    expect(retried.failed, isFalse);
    expect(retried.tasks, 2);
    expect(await database.countRows('tasks'), 2);
  });

  test('版本号升级后补齐缺失的表', () async {
    // 模拟一个「只有 tasks 表」的老库：升级路径上的兜底建表要能补齐
    for (final String table in <String>[
      'task_timer_configs',
      'focus_sessions',
      'timer_group_items',
    ]) {
      await database.db.execute('DROP TABLE IF EXISTS $table');
    }
    await FocusFlowDatabase.ensureSchema(database.db);

    final List<Map<String, Object?>> rows = await database.db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    final Set<String> tables =
        rows.map((Map<String, Object?> row) => row['name']! as String).toSet();
    for (final String table in kBusinessTables) {
      expect(tables, contains(table));
    }
  });
}
