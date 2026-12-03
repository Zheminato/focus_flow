import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:focus_flow/data/database/database_schema.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';

/// 「半个库」自愈测试。
///
/// 真机出过一次事故：某一版只把 `kDatabaseVersion` 提到了 4，DDL 没跟上，
/// 于是手机上的库 user_version = 4、却没有 plan_tags 表。之后再装带新功能的
/// 包，sqflite 认为「已经是最新版本」，onCreate / onUpgrade 都不触发，
/// 查询 plan_tags 直接抛 no such table，应用白屏。
void main() {
  sqfliteFfiInit();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('focus_flow_heal_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  /// 造一个「版本号 4、结构其实是 v1.0.0」的库：没有 plan_tags / tags，
  /// plans 也只有最原始的几列。
  Future<String> buildHalfMigratedDatabase() async {
    final String path = '${tempDir.path}/half.db';
    final Database raw = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: kDatabaseVersion,
        onCreate: (Database db, int version) async {
          // 与 V1.0.0 的真实结构一致：plans 的时间列叫 at
          await db.execute('''
            CREATE TABLE plans (
              id TEXT PRIMARY KEY,
              title TEXT NOT NULL,
              at INTEGER NOT NULL,
              note TEXT NOT NULL DEFAULT '',
              quadrant TEXT NOT NULL,
              is_done INTEGER NOT NULL DEFAULT 0,
              created_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE tasks (
              id TEXT PRIMARY KEY,
              title TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              quadrant TEXT NOT NULL,
              tag TEXT NOT NULL DEFAULT '',
              is_done INTEGER NOT NULL DEFAULT 0,
              sort_order INTEGER NOT NULL DEFAULT 0
            )
          ''');
          await db.execute('''
            CREATE TABLE app_kv (
              key TEXT PRIMARY KEY,
              value TEXT
            )
          ''');
        },
      ),
    );
    await raw.insert('plans', <String, Object?>{
      'id': 'plan_legacy',
      'title': '升级前就存在的计划',
      'at': DateTime(2026, 1, 1).millisecondsSinceEpoch,
      'quadrant': 'q1',
      'created_at': DateTime(2026, 1, 1).millisecondsSinceEpoch,
    });
    await raw.close();
    return path;
  }

  test('版本号已是 4 但缺表：打开后补齐 plan_tags / tags / timer_templates', () async {
    final String path = await buildHalfMigratedDatabase();

    final FocusFlowDatabase db = await FocusFlowDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(db.close);

    final List<Map<String, Object?>> tables = await db.db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    final Set<String> names = tables
        .map((Map<String, Object?> row) => row['name']! as String)
        .toSet();
    expect(names, contains('plan_tags'));
    expect(names, contains('task_tags'));
    expect(names, contains('tags'));
    expect(names, contains('timer_templates'));
    expect(names, contains('plan_series'));
  });

  test('版本号已是 4 但缺列：打开后把 v4 新增的列补上', () async {
    final String path = await buildHalfMigratedDatabase();

    final FocusFlowDatabase db = await FocusFlowDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(db.close);

    final Set<String> planColumns = (await db.db.rawQuery(
      'PRAGMA table_info(plans)',
    )).map((Map<String, Object?> row) => row['name']! as String).toSet();
    for (final String column in <String>[
      'end_at',
      'all_day',
      'scheduled',
      'series_id',
      'occurrence_key',
      'is_exception',
      'archived',
      'remind_before',
      'remind_due',
      'last_used_at',
      'updated_at',
    ]) {
      expect(planColumns, contains(column), reason: 'plans 缺列 $column');
    }

    final Set<String> taskColumns = (await db.db.rawQuery(
      'PRAGMA table_info(tasks)',
    )).map((Map<String, Object?> row) => row['name']! as String).toSet();
    expect(taskColumns, contains('archived'));
    expect(taskColumns, contains('last_used_at'));
  });

  test('自愈只补结构，不动老数据', () async {
    final String path = await buildHalfMigratedDatabase();

    final FocusFlowDatabase db = await FocusFlowDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(db.close);

    final List<Map<String, Object?>> rows = await db.db.query('plans');
    expect(rows, hasLength(1));
    expect(rows.single['id'], 'plan_legacy');
    expect(rows.single['title'], '升级前就存在的计划');
    // 新列走默认值：老计划仍然是有日期的、没归档、不提醒
    expect(rows.single['scheduled'], 1);
    expect(rows.single['archived'], 0);
    expect(rows.single['remind_before'], -1);
    expect(rows.single['last_used_at'], isNull);
  });

  test('重复打开不会因为列已存在而报错（补列是幂等的）', () async {
    final String path = await buildHalfMigratedDatabase();

    final FocusFlowDatabase first = await FocusFlowDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    await first.close();

    final FocusFlowDatabase second = await FocusFlowDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(second.close);

    final List<Map<String, Object?>> tables = await second.db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    expect(
      tables.any((Map<String, Object?> row) => row['name'] == 'plan_tags'),
      isTrue,
    );
  });
}
