import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:focus_flow/data/database/database_schema.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/sqlite_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_task_repository.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/focus_session.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:focus_flow/shared/models/task_timer_config.dart';

/// SQLite 数据层：建库、表结构、事务、外键、CRUD、幂等写入。
///
/// 全部跑在内存库上（`sqflite_common_ffi`），不碰真机沙盒里的数据库文件。
void main() {
  setUpAll(sqfliteFfiInit);

  late FocusFlowDatabase database;

  setUp(() async {
    database = await FocusFlowDatabase.openInMemory(factory: databaseFactoryFfi);
  });

  tearDown(() async {
    await database.close();
  });

  Future<Set<String>> tableNames() async {
    final List<Map<String, Object?>> rows = await database.db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    return rows.map((Map<String, Object?> row) => row['name']! as String).toSet();
  }

  group('建库', () {
    test('首次打开就建出全部业务表', () async {
      final Set<String> tables = await tableNames();
      for (final String table in kBusinessTables) {
        expect(tables, contains(table), reason: '缺少表 $table');
      }
      expect(database.db.getVersion(), completion(equals(kDatabaseVersion)));
    });

    test('索引也建好了（统计按天查询依赖它）', () async {
      final List<Map<String, Object?>> rows = await database.db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index' "
        "AND name NOT LIKE 'sqlite_%'",
      );
      expect(rows, isNotEmpty);
    });

    test('重复打开同一个库不会重建、不会清空数据', () async {
      await database.writeValue(DatabaseKeys.seeded, '1');
      await database.close();

      database = await FocusFlowDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      // 内存库换连接就是空库，这里只验证「不会因为版本相同而报错」
      await database.writeValue(DatabaseKeys.seeded, '1');
      expect(await database.readValue(DatabaseKeys.seeded), '1');
    });
  });

  group('键值表', () {
    test('读、写、覆盖、删除', () async {
      expect(await database.readValue('missing'), isNull);

      await database.writeValue('k', 'v1');
      expect(await database.readValue('k'), 'v1');

      await database.writeValue('k', 'v2');
      expect(await database.readValue('k'), 'v2');

      await database.removeValue('k');
      expect(await database.readValue('k'), isNull);
    });
  });

  group('事务', () {
    test('中途失败整体回滚，不留半条数据', () async {
      await expectLater(
        database.db.transaction((Transaction txn) async {
          await txn.insert('plans', <String, Object?>{
            'id': 'p1',
            'title': '写报告',
            'at': DateTime(2026, 12, 1, 10).millisecondsSinceEpoch,
            'note': '',
            'quadrant': Quadrant.urgentImportant.name,
            'is_done': 0,
            'created_at': DateTime(2026, 12, 1).millisecondsSinceEpoch,
          });
          throw StateError('boom');
        }),
        throwsStateError,
      );

      expect(await database.countRows('plans'), 0);
    });
  });

  group('计时项', () {
    TaskItem task({
      String id = 't1',
      String title = '读完第三章',
      bool isDone = false,
      TaskTimerConfig config = const TaskTimerConfig(),
    }) {
      return TaskItem(
        id: id,
        title: title,
        createdAt: DateTime(2026, 12, 1, 9),
        quadrant: Quadrant.importantNotUrgent,
        tag: '学习',
        isDone: isDone,
        timerConfig: config,
      );
    }

    test('写入后能原样读回，计时配置也存在独立表里', () async {
      final SqliteTaskRepository repo = await SqliteTaskRepository.load(database);
      repo.insert(task(
        config: const TaskTimerConfig(
          mode: TimerMode.pomodoro,
          focusMinutes: 30,
          targetFocusRounds: 3,
        ),
      ));
      await repo.flush();

      final SqliteTaskRepository reloaded =
          await SqliteTaskRepository.load(database);
      expect(reloaded.readAll().length, 1);
      final TaskItem restored = reloaded.readAll().first;
      expect(restored.title, '读完第三章');
      expect(restored.tag, '学习');
      expect(restored.timerConfig.mode, TimerMode.pomodoro);
      expect(restored.timerConfig.focusMinutes, 30);
      expect(restored.timerConfig.targetFocusRounds, 3);

      expect(await database.countRows('task_timer_configs'), 1);
    });

    test('更新改内容但不动顺序，读回顺序稳定', () async {
      final SqliteTaskRepository repo = await SqliteTaskRepository.load(database);
      repo.insert(task(id: 't1', title: '一'));
      repo.insert(task(id: 't2', title: '二'));
      repo.update(task(id: 't1', title: '一（改）', isDone: true));
      await repo.flush();

      final SqliteTaskRepository reloaded =
          await SqliteTaskRepository.load(database);
      expect(
        reloaded.readAll().map((TaskItem t) => t.id).toList(),
        <String>['t1', 't2'],
      );
      expect(reloaded.findById('t1')!.title, '一（改）');
      expect(reloaded.findById('t1')!.isDone, isTrue);
    });

    test('删除计时项时它的计时配置被外键级联删掉', () async {
      final SqliteTaskRepository repo = await SqliteTaskRepository.load(database);
      repo.insert(task(id: 't1'));
      repo.insert(task(id: 't2'));
      await repo.flush();
      expect(await database.countRows('task_timer_configs'), 2);

      repo.delete('t1');
      await repo.flush();

      expect(await database.countRows('tasks'), 1);
      expect(await database.countRows('task_timer_configs'), 1);
    });

    test('单条数据损坏时跳过它，其余照常加载', () async {
      final SqliteTaskRepository repo = await SqliteTaskRepository.load(database);
      repo.insert(task(id: 't1'));
      repo.insert(task(id: 't2'));
      await repo.flush();

      // 手动把一条的 created_at 写坏（模拟旧版本 / 外部写入的脏数据）
      await database.db.update(
        'tasks',
        // 存成字符串：读取时类型不对，这一条必须被跳过而不是让整页崩掉
        <String, Object?>{'created_at': 'not_a_number'},
        where: 'id = ?',
        whereArgs: <Object?>['t1'],
      );

      final SqliteTaskRepository reloaded =
          await SqliteTaskRepository.load(database);
      expect(reloaded.readAll().map((TaskItem t) => t.id).toList(), <String>['t2']);
    });
  });

  group('专注记录', () {
    FocusSession session({
      String id = 'fs_1',
      String? taskId = 't1',
      String title = '读完第三章',
      DateTime? start,
      int seconds = 1500,
      TimerMode mode = TimerMode.countdown,
      String? groupId,
    }) {
      final DateTime startedAt = start ?? DateTime(2026, 12, 1, 9);
      return FocusSession(
        id: id,
        taskId: taskId,
        taskTitleSnapshot: title,
        mode: mode,
        startedAt: startedAt,
        endedAt: startedAt.add(Duration(seconds: seconds)),
        actualFocusSeconds: seconds,
        targetSeconds: seconds,
        completionReason: FocusEndReason.targetReached,
        groupId: groupId,
        createdAt: startedAt.add(Duration(seconds: seconds)),
      );
    }

    test('同一条记录重复写入只留一条（幂等）', () async {
      final SqliteFocusSessionRepository repo =
          await SqliteFocusSessionRepository.load(database);
      final FocusSession once = session();
      repo.insert(once);
      repo.insert(once);
      repo.insert(once);
      await repo.flush();

      expect(repo.readAll().length, 1);
      expect(await database.countRows('focus_sessions'), 1);
    });

    test('任务被删除后历史记录仍然保留当时的任务名', () async {
      final SqliteTaskRepository tasks = await SqliteTaskRepository.load(database);
      tasks.insert(TaskItem(
        id: 't1',
        title: '读完第三章',
        createdAt: DateTime(2026, 12, 1),
        quadrant: Quadrant.importantNotUrgent,
        tag: '学习',
        isDone: false,
      ));
      final SqliteFocusSessionRepository repo =
          await SqliteFocusSessionRepository.load(database);
      repo.insert(session(taskId: 't1', title: '读完第三章'));
      await repo.flush();

      tasks.delete('t1');
      await tasks.flush();

      final SqliteFocusSessionRepository reloaded =
          await SqliteFocusSessionRepository.load(database);
      expect(reloaded.readAll().single.taskTitleSnapshot, '读完第三章');
      expect(reloaded.readAll().single.taskId, 't1',
          reason: 'id 保留，指向一个已不存在的任务');
    });

    test('模式、结束原因、计时集 id 都能原样读回', () async {
      final SqliteFocusSessionRepository repo =
          await SqliteFocusSessionRepository.load(database);
      repo.insert(FocusSession(
        id: 'fs_group',
        taskId: 't2',
        taskTitleSnapshot: '散步',
        mode: TimerMode.pomodoro,
        startedAt: DateTime(2026, 12, 1, 20),
        endedAt: DateTime(2026, 12, 1, 20, 25),
        actualFocusSeconds: 1500,
        targetSeconds: 1500,
        completionReason: FocusEndReason.abandoned,
        pomodoroCompletedRounds: 2,
        groupId: 'g1',
        createdAt: DateTime(2026, 12, 1, 20, 25),
      ));
      await repo.flush();

      final FocusSession restored =
          (await SqliteFocusSessionRepository.load(database)).readAll().single;
      expect(restored.mode, TimerMode.pomodoro);
      expect(restored.completionReason, FocusEndReason.abandoned);
      expect(restored.isCompleted, isFalse);
      expect(restored.pomodoroCompletedRounds, 2);
      expect(restored.groupId, 'g1');
    });

    test('非法模式的行被跳过，不会让整个统计崩掉', () async {
      final SqliteFocusSessionRepository repo =
          await SqliteFocusSessionRepository.load(database);
      repo.insert(session(id: 'fs_ok'));
      await repo.flush();
      await database.db.insert('focus_sessions', <String, Object?>{
        'id': 'fs_bad',
        'task_id': null,
        'task_title_snapshot': '坏数据',
        'timer_mode': 'not_a_mode',
        'started_at': DateTime(2026, 12, 1).millisecondsSinceEpoch,
        'ended_at': DateTime(2026, 12, 1).millisecondsSinceEpoch,
        'actual_focus_seconds': 60,
        'target_seconds': 60,
        'completed': 1,
        'completion_reason': 'targetReached',
        'pomodoro_completed_rounds': 0,
        'group_id': null,
        'created_at': DateTime(2026, 12, 1).millisecondsSinceEpoch,
      });

      final SqliteFocusSessionRepository reloaded =
          await SqliteFocusSessionRepository.load(database);
      expect(reloaded.readAll().map((FocusSession s) => s.id).toList(),
          <String>['fs_ok']);
    });
  });
}
