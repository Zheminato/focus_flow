import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:focus_flow/data/database/database_schema.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_tag_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_timer_template_repository.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:focus_flow/shared/models/timer_template.dart';

/// V1.0.0（schema 3）→ V1.1.0（schema 4）的真机升级路径。
///
/// V1.0.0 已经发出去过，用户手机上就躺着一个 version = 3 的库。
/// 这一组测试守的是「老库升级后，老数据一条不少、新功能默认是关的」：
/// - 老计划不会因为新增 `scheduled` 列突然变成「未安排」；
/// - 老计划不会因为新增 `remind_before` 列突然开始推提醒；
/// - 老任务的 `archived` 是 0、`last_used_at` 是 NULL。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  late Directory tempDir;
  late String dbPath;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('focus_flow_v3_');
    dbPath = '${tempDir.path}/${FocusFlowDatabase.fileName}';
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  /// V1.0.0 时的 tasks 表：没有 archived / last_used_at
  const String v3Tasks = '''
    CREATE TABLE tasks (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      quadrant TEXT NOT NULL,
      tag TEXT NOT NULL DEFAULT '',
      is_done INTEGER NOT NULL DEFAULT 0,
      sort_order INTEGER NOT NULL DEFAULT 0
    )
  ''';

  /// V1.0.0 时的 plans 表：只有标题、时刻、备注、象限、完成与创建时间
  const String v3Plans = '''
    CREATE TABLE plans (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      at INTEGER NOT NULL,
      note TEXT NOT NULL DEFAULT '',
      quadrant TEXT NOT NULL,
      is_done INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL
    )
  ''';

  /// 造一个 V1.0.0 的库并塞两条真实形状的老数据
  Future<void> seedV3Database() async {
    final Database legacy = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (Database db, int version) async {
          await db.execute(v3Tasks);
          await db.execute(v3Plans);
          await db.execute(
            'CREATE TABLE app_kv (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
        },
      ),
    );

    await legacy.insert('tasks', <String, Object?>{
      'id': 't_old',
      'title': '老任务',
      'created_at': DateTime(2026, 11, 1, 9).millisecondsSinceEpoch,
      'quadrant': 'q1',
      'tag': '工作',
      'is_done': 0,
      'sort_order': 0,
    });
    await legacy.insert('plans', <String, Object?>{
      'id': 'p_old',
      'title': '老计划',
      'at': DateTime(2026, 11, 2, 10).millisecondsSinceEpoch,
      'note': '老备注',
      'quadrant': 'q2',
      'is_done': 1,
      'created_at': DateTime(2026, 11, 1, 9).millisecondsSinceEpoch,
    });
    await legacy.insert('app_kv', <String, Object?>{
      'key': DatabaseKeys.seeded,
      'value': '1',
    });
    await legacy.close();
  }

  Future<FocusFlowDatabase> upgrade() {
    // 走正式的 open()：version = kDatabaseVersion，会触发 onUpgrade
    return FocusFlowDatabase.open(factory: databaseFactoryFfi, path: dbPath);
  }

  test('版本号真的从 3 升到 4', () async {
    await seedV3Database();
    final FocusFlowDatabase db = await upgrade();
    addTearDown(db.close);

    expect(await db.db.getVersion(), 4);
    expect(kDatabaseVersion, 4);
  });

  test('老数据一条不少，内容原样', () async {
    await seedV3Database();
    final FocusFlowDatabase db = await upgrade();
    addTearDown(db.close);

    expect(await db.countRows('tasks'), 1);
    expect(await db.countRows('plans'), 1);
    expect(await db.readValue(DatabaseKeys.seeded), '1');

    final SqliteTaskRepository tasks = await SqliteTaskRepository.load(db);
    final TaskItem task = tasks.findById('t_old')!;
    expect(task.title, '老任务');
    expect(task.isDone, isFalse);

    final SqlitePlanRepository plans = await SqlitePlanRepository.load(db);
    final PlanEntry plan = plans.findById('p_old')!;
    expect(plan.title, '老计划');
    expect(plan.note, '老备注');
    expect(plan.isDone, isTrue);
    expect(plan.at, DateTime(2026, 11, 2, 10));
  });

  test('新增列对老数据取「保持原样」的默认值', () async {
    await seedV3Database();
    final FocusFlowDatabase db = await upgrade();
    addTearDown(db.close);

    final Map<String, Object?> plan = (await db.db.query(
      'plans',
      where: 'id = ?',
      whereArgs: <Object?>['p_old'],
    )).single;
    // 有日期的老计划就是「已安排」，不能因为升级掉进未安排任务区
    expect(plan['scheduled'], 1);
    expect(plan['archived'], 0);
    expect(plan['all_day'], 0);
    expect(plan['is_exception'], 0);
    // 提醒默认关闭：升级不该让用户莫名其妙收到推送
    expect(plan['remind_before'], -1);
    expect(plan['remind_due'], 0);
    expect(plan['end_at'], isNull);
    expect(plan['series_id'], isNull);
    expect(plan['occurrence_key'], isNull);

    final Map<String, Object?> task = (await db.db.query(
      'tasks',
      where: 'id = ?',
      whereArgs: <Object?>['t_old'],
    )).single;
    expect(task['archived'], 0);
    expect(task['last_used_at'], isNull);
  });

  test('新增的表与索引都建好了', () async {
    await seedV3Database();
    final FocusFlowDatabase db = await upgrade();
    addTearDown(db.close);

    final List<Map<String, Object?>> rows = await db.db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    final Set<String> tables =
        rows.map((Map<String, Object?> row) => row['name']! as String).toSet();
    for (final String table in kBusinessTables) {
      expect(tables, contains(table), reason: '缺表 $table');
    }

    final List<Map<String, Object?>> indexes = await db.db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'index'",
    );
    final Set<String> names =
        indexes.map((Map<String, Object?> row) => row['name']! as String).toSet();
    expect(names, contains('idx_plans_occurrence'));
    expect(names, contains('idx_task_tags_tag'));
  });

  test('新建的标签表能直接用，老任务不会凭空多出标签', () async {
    await seedV3Database();
    final FocusFlowDatabase db = await upgrade();
    addTearDown(db.close);

    final SqliteTaskRepository tasks = await SqliteTaskRepository.load(db);
    expect(tasks.findById('t_old')!.tagIds, isEmpty);

    final SqliteTagRepository tags = await SqliteTagRepository.load(db);
    expect(tags.readAllScopes(), isEmpty);
    expect(await db.countRows('task_tags'), 0);
    expect(await db.countRows('plan_tags'), 0);
  });

  test('升级后计时模板自动补齐三个内置模板', () async {
    await seedV3Database();
    final FocusFlowDatabase db = await upgrade();
    addTearDown(db.close);

    final SqliteTimerTemplateRepository templates =
        await SqliteTimerTemplateRepository.load(db);
    final List<TimerTemplate> all = templates.readAll();
    expect(all.length, 3);
    expect(all.every((TimerTemplate t) => t.builtin), isTrue);
    expect(
      all.map((TimerTemplate t) => t.config.focusMinutes).toList(),
      containsAll(<int>[25, 50, 15]),
    );
  });

  test('部分唯一索引生效：同一系列的同一槽位插不进第二行', () async {
    await seedV3Database();
    final FocusFlowDatabase db = await upgrade();
    addTearDown(db.close);

    Map<String, Object?> occurrence(String id) => <String, Object?>{
          'id': id,
          'title': '重复的',
          'at': DateTime(2026, 12, 1, 9).millisecondsSinceEpoch,
          'note': '',
          'quadrant': 'q1',
          'is_done': 0,
          'created_at': DateTime(2026, 11, 1).millisecondsSinceEpoch,
          'series_id': 's1',
          'occurrence_key': '2026-12-01',
        };

    await db.db.insert('plans', occurrence('a'));
    await expectLater(
      db.db.insert('plans', occurrence('b')),
      throwsA(isA<DatabaseException>()),
    );

    // 没有 series_id 的普通计划不受这个索引限制（WHERE 子句放过它们）
    await db.db.insert('plans', <String, Object?>{
      'id': 'c',
      'title': '单次计划',
      'at': DateTime(2026, 12, 1, 9).millisecondsSinceEpoch,
      'note': '',
      'quadrant': 'q1',
      'is_done': 0,
      'created_at': DateTime(2026, 11, 1).millisecondsSinceEpoch,
    });
    expect(await db.countRows('plans'), 3);
  });

  test('重复执行升级语句不会炸（幂等）', () async {
    await seedV3Database();
    final FocusFlowDatabase db = await upgrade();
    addTearDown(db.close);

    // 再跑一遍兜底建表：全部 IF NOT EXISTS，应当安静通过
    await FocusFlowDatabase.ensureSchema(db.db);
    expect(await db.countRows('plans'), 1);
  });
}
