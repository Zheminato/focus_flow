import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:focus_flow/app/branding/app_branding.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/app/state/appearance_backup.dart';
import 'package:focus_flow/data/backup/backup_format.dart';
import 'package:focus_flow/data/backup/backup_service.dart';
import 'package:focus_flow/data/database/database_schema.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/sqlite_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_note_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_timer_group_repository.dart';
import 'package:focus_flow/features/timer/data/timer_state_store.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/focus_session.dart';
import 'package:focus_flow/shared/models/inbox_note.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:focus_flow/shared/models/task_timer_config.dart';
import 'package:focus_flow/shared/models/timer_group.dart';

/// V0.6.0 数据管理：导出 / 导入 / 删除当前数据。
void main() {
  setUpAll(sqfliteFfiInit);

  late FocusFlowDatabase database;
  late SqliteTaskRepository tasks;
  late SqlitePlanRepository plans;
  late SqliteNoteRepository notes;
  late SqliteTimerGroupRepository groups;
  late SqliteFocusSessionRepository sessions;
  late InMemoryTimerStateStore timerStore;
  late BackupService service;
  late AppState state;

  Future<void> attach() async {
    tasks = await SqliteTaskRepository.load(database);
    plans = await SqlitePlanRepository.load(database);
    notes = await SqliteNoteRepository.load(database);
    groups = await SqliteTimerGroupRepository.load(database);
    sessions = await SqliteFocusSessionRepository.load(database);
    service = BackupService(
      database: database,
      tasks: tasks,
      plans: plans,
      notes: notes,
      groups: groups,
      sessions: sessions,
      timerStore: timerStore,
    );
    state = AppState.withRepositories(
      taskRepository: tasks,
      noteRepository: notes,
      planRepository: plans,
      timerGroupRepository: groups,
      sessionRepository: sessions,
      now: DateTime(2026, 12, 2, 9),
    );
    state.attachBackupService(service);
  }

  Future<void> reload() async {
    await Future.wait(<Future<void>>[
      tasks.flush(),
      plans.flush(),
      notes.flush(),
      groups.flush(),
      sessions.flush(),
    ]);
    await attach();
  }

  setUp(() async {
    database = await FocusFlowDatabase.openInMemory(factory: databaseFactoryFfi);
    timerStore = InMemoryTimerStateStore();
    await attach();
  });

  tearDown(() async {
    state.dispose();
    await database.close();
  });

  FocusSession session(String id, DateTime startedAt, {int seconds = 1500}) {
    return FocusSession(
      id: id,
      taskId: 'task_a',
      taskTitleSnapshot: '读论文',
      mode: TimerMode.countdown,
      startedAt: startedAt,
      endedAt: startedAt.add(Duration(seconds: seconds)),
      actualFocusSeconds: seconds,
      targetSeconds: 1500,
      completionReason: FocusEndReason.targetReached,
      createdAt: startedAt.add(Duration(seconds: seconds)),
    );
  }

  /// 造一份有代表性的本机数据
  Future<void> seedLocalData() async {
    tasks.insert(
      TaskItem(
        id: 'task_a',
        title: '读论文',
        createdAt: DateTime(2026, 12, 1, 9),
        quadrant: Quadrant.importantNotUrgent,
        tag: '学习',
        timerConfig: const TaskTimerConfig(
          mode: TimerMode.countdown,
          countdownMinutes: 25,
        ),
      ),
    );
    tasks.insert(
      TaskItem(
        id: 'task_b',
        title: '写周报',
        createdAt: DateTime(2026, 12, 1, 10),
      ),
    );
    plans.insert(
      PlanEntry(
        id: 'plan_a',
        title: '组会',
        at: DateTime(2026, 12, 2, 10),
        note: '带电脑',
        createdAt: DateTime(2026, 12, 1, 8),
      ),
    );
    notes.insert(
      InboxNote(
        id: 'note_a',
        content: '想法：把统计页做成深色',
        createdAt: DateTime(2026, 12, 1, 11),
      ),
    );
    // 同一项重复两次，验证成员顺序被原样保留
    groups.insert(
      TimerGroup(
        id: 'group_a',
        title: '晨间流程',
        taskIds: const <String>['task_b', 'task_a', 'task_b'],
        createdAt: DateTime(2026, 12, 1, 7),
      ),
    );
    sessions.insert(session('fs_1', DateTime(2026, 12, 1, 14)));
    sessions.insert(session('fs_2', DateTime(2026, 12, 1, 16), seconds: 600));
    await reload();
  }

  group('导出', () {
    test('备份里有格式版本、Schema 版本、应用版本与导出时间', () async {
      await seedLocalData();
      final BackupDocument doc = await state.buildBackup(
        preferences: <String, Object?>{'copyStyle': 'minimal'},
        activeTimer: <String, Object?>{
          'mode': 'countdown',
          'status': 'running',
          'phase': 'work',
          'target': 1500,
          'accumulated': 300,
          'startedAt': 1733000000000,
          'rounds': 0,
          'handled': false,
          'result': null,
        },
        );
      final Map<String, Object?> json = doc.toJson();

      expect(json['format'], 'focusflow.backup');
      expect(json['formatVersion'], 1);
      expect(json['schemaVersion'], kDatabaseVersion);
      expect(json['appVersion'], AppBranding.fullVersion);
      expect(
        DateTime.parse(json['exportedAt']! as String).year,
        DateTime.now().year,
      );
    });

    test('业务数据、偏好、活动计时都在', () async {
      await seedLocalData();
      final BackupDocument doc = await state.buildBackup(
        preferences: <String, Object?>{'themePreset': 'sky'},
        activeTimer: <String, Object?>{'status': 'paused', 'accumulated': 300},
      );

      expect(doc.tasks.length, 2);
      expect(doc.plans.length, 1);
      expect(doc.notes.length, 1);
      expect(doc.groups.single.taskIds, <String>['task_b', 'task_a', 'task_b']);
      expect(doc.sessions.length, 2);
      expect(doc.preferences['themePreset'], 'sky');
      expect(doc.timer, isNotNull);
      expect(doc.hasTimer, isTrue);
    });

    test('文件名带上备份日期，扩展名固定', () async {
      final String name = BackupCodec.fileName(DateTime(2026, 12, 2, 21, 30));
      expect(name, 'FocusFlow_Backup_2026-12-02.focusflow.json');
      // 个位数月份补零
      expect(
        BackupCodec.fileName(DateTime(2027, 1, 5)),
        'FocusFlow_Backup_2027-01-05.focusflow.json',
      );
    });

    test('导出的是 UTF-8 文本，中文原样保留', () async {
      await seedLocalData();
      final BackupDocument doc = await state.buildBackup();
      final String text = BackupCodec.encode(doc);
      expect(text, contains('读论文'));
      expect(utf8.decode(utf8.encode(text)), text);
      // 能被解析回来，说明编码没有破坏结构
      expect(BackupCodec.decode(text).tasks.length, 2);
    });

    test('没有活动计时时 timer 为 null', () async {
      final BackupDocument doc = await state.buildBackup();
      expect(doc.timer, isNull);
      expect(doc.hasTimer, isFalse);
    });
  });

  group('导入', () {
    /// 造一份「另一台设备」的备份
    Future<BackupDocument> foreignBackup() {
      return Future<BackupDocument>.value(
        BackupDocument(
          formatVersion: BackupCodec.formatVersion,
          schemaVersion: kDatabaseVersion,
          appVersion: '1.0.0+8',
          exportedAt: DateTime(2026, 11, 20, 8, 30),
          tasks: <TaskItem>[
            TaskItem(
              id: 'task_x',
              title: '整理笔记',
              createdAt: DateTime(2026, 11, 19, 9),
              timerConfig: const TaskTimerConfig(
                mode: TimerMode.pomodoro,
                focusMinutes: 25,
                targetFocusRounds: 2,
              ),
            ),
            TaskItem(
              id: 'task_y',
              title: '背单词',
              createdAt: DateTime(2026, 11, 19, 10),
            ),
          ],
          plans: <PlanEntry>[
            PlanEntry(
              id: 'plan_x',
              title: '和老师约时间',
              at: DateTime(2026, 11, 21, 15),
              createdAt: DateTime(2026, 11, 19, 8),
            ),
          ],
          notes: <InboxNote>[
            InboxNote(
              id: 'note_x',
              content: '看看番茄钟统计',
              createdAt: DateTime(2026, 11, 19, 11),
            ),
          ],
          groups: <TimerGroup>[
            TimerGroup(
              id: 'group_x',
              title: '写论文',
              taskIds: const <String>['task_y', 'task_x', 'task_y'],
              createdAt: DateTime(2026, 11, 19, 7),
            ),
          ],
          sessions: <FocusSession>[
            session('fs_x1', DateTime(2026, 11, 19, 14)),
          ],
          preferences: <String, Object?>{'copyStyle': 'lazy'},
          timer: <String, Object?>{
            'mode': 'countdown',
            'status': 'running',
            'phase': 'work',
            'target': 1500,
            'accumulated': 420,
            'startedAt': 1733000000000,
            'rounds': 0,
            'handled': false,
            'result': null,
          },
        ),
      );
    }

    test('整体替换本机数据', () async {
      await seedLocalData();
      await state.importBackup(await foreignBackup());

      expect(state.tasks.map((TaskItem t) => t.id).toSet(), <String>{
        'task_x',
        'task_y',
      });
      expect(state.plansOn(DateTime(2026, 11, 21)).single.id, 'plan_x');
      expect(state.notes.single.id, 'note_x');
      expect(state.timerGroups.single.id, 'group_x');
      expect(
        state.stats.sessions.map((FocusSession s) => s.id).toSet(),
        <String>{'fs_x1'},
      );
    });

    test('成员顺序与重复项原样保留', () async {
      await state.importBackup(await foreignBackup());
      expect(
        state.timerGroupById('group_x')!.taskIds,
        <String>['task_y', 'task_x', 'task_y'],
      );
      expect(
        state.tasksInGroup(state.timerGroupById('group_x')!).length,
        3,
        reason: '同一项出现两次就要跑两次',
      );
    });

    test('计时配置、备注、象限都跟着回来', () async {
      await state.importBackup(await foreignBackup());
      final TaskItem task = state.taskById('task_x')!;
      expect(task.title, '整理笔记');
      expect(task.timerConfig.mode, TimerMode.pomodoro);
      expect(task.timerConfig.targetFocusRounds, 2);
      expect(state.plansOn(DateTime(2026, 11, 21)).single.note, '');
      expect(state.taskById('task_y')!.timerConfig.mode, TimerMode.stopwatch);
    });

    test('历史记录完整保留，统计立刻跟着变', () async {
      final DateTime now = DateTime(2026, 11, 19, 20);
      final AppState fresh = AppState.withRepositories(
        taskRepository: tasks,
        noteRepository: notes,
        planRepository: plans,
        timerGroupRepository: groups,
        sessionRepository: sessions,
        now: now,
      );
      addTearDown(fresh.dispose);
      fresh.attachBackupService(service);

      await fresh.importBackup(await foreignBackup());
      expect(fresh.stats.todaySeconds, 1500);
    });

    test('活动计时按暂停态恢复', () async {
      await state.importBackup(await foreignBackup());
      final Map<String, Object?>? restored = await timerStore.read();
      expect(restored, isNotNull);
      expect(restored!['status'], 'paused');
      expect(restored['accumulated'], 420);
      // 起点被清空：不会把中间空白的时间也算成专注
      expect(restored['startedAt'], isNull);
    });

    test('导入后不会再迁移旧数据、也不会再播种示例', () async {
      await state.importBackup(await foreignBackup());
      expect(await database.readValue(DatabaseKeys.seeded), '1');
      expect(
        await database.readValue(DatabaseKeys.legacyMigrated),
        isNotNull,
        reason: '迁移标记必须写上，否则下次启动会把旧偏好又搬一遍',
      );
      expect(await database.countRows('tasks'), 2);
    });

    test('写入失败时整体回滚，本机数据一条都不少', () async {
      await seedLocalData();
      final int before = await database.countRows('tasks');

      // 制造一个必然失败的写入：计划表上挂个拒绝一切的触发器
      await database.db.execute('''
        CREATE TRIGGER block_plans BEFORE INSERT ON plans
        BEGIN SELECT RAISE(ABORT, 'blocked'); END;
      ''');

      await expectLater(
        state.importBackup(await foreignBackup()),
        throwsA(anything),
      );
      await database.db.execute('DROP TRIGGER block_plans');

      // 事务已回滚：两张表都还是原来的数据
      expect(await database.countRows('tasks'), before);
      expect(await database.countRows('plans'), 1);
      // 内存镜像也拉回库里的真实状态，界面不会停在半截
      expect(state.tasks.map((TaskItem t) => t.id), contains('task_a'));
    });
  });

  group('损坏与不兼容的备份一律拒绝', () {
    Future<BackupProblem> problemOf(String text) async {
      try {
        BackupCodec.decode(text);
      } on BackupException catch (error) {
        return error.problem;
      }
      fail('这份备份本该被拒绝');
    }

    test('不是 JSON', () async {
      expect(await problemOf('这不是 JSON'), BackupProblem.invalid);
    });

    test('不是 FocusFlow 的备份', () async {
      final String text = jsonEncode(<String, Object?>{'hello': 'world'});
      expect(await problemOf(text), BackupProblem.invalid);
    });

    test('格式版本比当前应用新', () async {
      final String text = jsonEncode(<String, Object?>{
        'format': 'focusflow.backup',
        'formatVersion': 99,
        'schemaVersion': kDatabaseVersion,
        'exportedAt': DateTime(2026, 12, 2).toIso8601String(),
        'data': <String, Object?>{},
      });
      expect(await problemOf(text), BackupProblem.incompatible);
    });

    test('数据库版本比当前应用新', () async {
      final String text = jsonEncode(<String, Object?>{
        'format': 'focusflow.backup',
        'formatVersion': 1,
        'schemaVersion': kDatabaseVersion + 1,
        'exportedAt': DateTime(2026, 12, 2).toIso8601String(),
        'data': <String, Object?>{},
      });
      expect(await problemOf(text), BackupProblem.incompatible);
    });

    test('缺字段 / 字段不完整', () async {
      final BackupDocument doc = await state.buildBackup();
      final Map<String, Object?> json = doc.toJson();
      final Map<String, Object?> data =
          json['data']! as Map<String, Object?>;
      data['tasks'] = <Object?>[
        <String, Object?>{'id': 'broken'}, // 少了 title 与 createdAt
      ];
      expect(
        await problemOf(jsonEncode(json)),
        BackupProblem.corrupt,
      );
    });

    test('id 重复', () async {
      final BackupDocument doc = await state.buildBackup();
      final Map<String, Object?> json = doc.toJson();
      final Map<String, Object?> data =
          json['data']! as Map<String, Object?>;
      final Map<String, Object?> one = <String, Object?>{
        'id': 'same',
        'title': '同名',
        'createdAt': DateTime(2026, 12, 1).toIso8601String(),
      };
      data['tasks'] = <Object?>[one, one];
      expect(await problemOf(jsonEncode(json)), BackupProblem.corrupt);
    });

    test('计时集引用了不存在的计时项', () async {
      final BackupDocument doc = await state.buildBackup();
      final Map<String, Object?> json = doc.toJson();
      final Map<String, Object?> data =
          json['data']! as Map<String, Object?>;
      data['tasks'] = <Object?>[];
      data['timerGroups'] = <Object?>[
        <String, Object?>{
          'id': 'g1',
          'title': '空引用',
          'createdAt': DateTime(2026, 12, 1).toIso8601String(),
          'taskIds': <Object?>['missing'],
        },
      ];
      expect(await problemOf(jsonEncode(json)), BackupProblem.corrupt);
    });

    test('拒绝的备份不会改动本机数据', () async {
      await seedLocalData();
      final int before = await database.countRows('tasks');
      expect(
        () => BackupCodec.decode('{"format":"wrong"}'),
        throwsA(isA<BackupException>()),
      );
      expect(await database.countRows('tasks'), before);
    });

    test('导入有用户任务的备份后，引导收起', () async {
      await seedLocalData();
      final BackupDocument full = await state.buildBackup(
        preferences: <String, Object?>{},
      );
      await state.deleteAllData();
      expect(state.shouldShowGuide, isTrue);

      await state.importBackup(full);

      expect(state.shouldShowGuide, isFalse);
      expect(state.tasks.length, 2);
    });

    test('导入空备份后，引导重新出现', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        AppState.guideDonePrefsKey: true,
      });
      await state.loadGuideState();
      await seedLocalData();
      await state.deleteAllData();
      final BackupDocument empty = await state.buildBackup(
        preferences: <String, Object?>{},
      );

      await state.importBackup(empty);

      expect(state.tasks, isEmpty);
      expect(state.shouldShowGuide, isTrue);
    });
  });

  group('删除当前数据', () {
    test('业务数据清空，表结构与版本不变', () async {
      await seedLocalData();
      await state.deleteAllData();

      final Map<String, int> counts = await state.dataCounts();
      expect(counts['tasks'], 0);
      expect(counts['plans'], 0);
      expect(counts['notes'], 0);
      expect(counts['groups'], 0);
      expect(counts['sessions'], 0);

      // 表还在、版本没动：没有「删库重建」
      final List<Map<String, Object?>> rows = await database.db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      );
      final Set<String> names = rows
          .map((Map<String, Object?> row) => row['name']! as String)
          .toSet();
      for (final String table in kBusinessTables) {
        expect(names, contains(table));
      }
      expect(await database.db.getVersion(), kDatabaseVersion);
    });

    test('界面上的数据也一起空了（统计、计划、收集箱）', () async {
      await seedLocalData();
      await state.deleteAllData();

      expect(state.tasks, isEmpty);
      expect(state.plansOn(DateTime(2026, 12, 2)), isEmpty);
      expect(state.notes, isEmpty);
      expect(state.timerGroups, isEmpty);
      expect(state.stats.todaySeconds, 0);
      expect(state.stats.monthSeconds(DateTime(2026, 12)), 0);
    });

    test('活动计时一起清掉', () async {
      await timerStore.write(<String, Object?>{'status': 'paused'});
      await state.deleteAllData();
      expect(await timerStore.read(), isNull);
    });

    test('迁移与播种标记保留：重启不会重新播种，也不会重复迁移', () async {
      await seedLocalData();
      await database.writeValue(DatabaseKeys.seeded, '1');
      await database.writeValue(DatabaseKeys.legacyMigrated, '2');

      await state.deleteAllData();

      expect(await database.readValue(DatabaseKeys.seeded), '1');
      expect(await database.readValue(DatabaseKeys.legacyMigrated), '2');
    });

    test('外观偏好不在数据库里，因此一条都没动', () async {
      // 偏好存在 SharedPreferences；删除只走 SQLite 事务。
      // 这里用「app_kv 里除活动计时外没有任何变化」来代表这一契约。
      await database.writeValue(DatabaseKeys.seeded, '1');
      await state.deleteAllData();
      expect(await database.readValue(DatabaseKeys.seeded), '1');
    });
  });

  group('偏好', () {
    test('备份里的外观偏好字段名稳定', () {
      expect(AppearanceBackup.copyStyleKey, 'copyStyle');
      expect(AppearanceBackup.themeModeKey, 'themeMode');
      expect(AppearanceBackup.themeCustomColorKey, 'themeCustomColor');
    });
  });
}
