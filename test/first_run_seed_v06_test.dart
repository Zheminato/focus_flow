import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/sqlite_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_note_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_timer_group_repository.dart';
import 'package:focus_flow/data/seed/first_run_seed.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/inbox_note.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/sample_content.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:focus_flow/shared/models/timer_group.dart';

/// V0.6.0 首次安装：只写一个示例计时集，计划 / 收集箱 / 统计全部空白。
void main() {
  setUpAll(sqfliteFfiInit);

  late FocusFlowDatabase database;
  late SqliteTaskRepository tasks;
  late SqlitePlanRepository plans;
  late SqliteNoteRepository notes;
  late SqliteTimerGroupRepository groups;

  Future<void> attach() async {
    tasks = await SqliteTaskRepository.load(database);
    plans = await SqlitePlanRepository.load(database);
    notes = await SqliteNoteRepository.load(database);
    groups = await SqliteTimerGroupRepository.load(database);
  }

  Future<void> reload() async {
    // 仓储是「内存镜像 + 串行写穿透」：重读之前必须先把排队中的写入落盘，
    // 否则会读到「还没写完」的库，把内存镜像清成半截状态。
    await Future.wait(<Future<void>>[
      tasks.flush(),
      plans.flush(),
      notes.flush(),
      groups.flush(),
    ]);
    await attach();
  }

  Future<bool> seed() => FirstRunSeeder.seedIfNeeded(
    database: database,
    tasks: tasks,
    plans: plans,
    notes: notes,
    groups: groups,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    database = await FocusFlowDatabase.openInMemory(factory: databaseFactoryFfi);
    await attach();
  });

  tearDown(() async {
    await database.close();
  });

  group('首次安装只写一个示例计时集', () {
    test('写三项示例计时项 + 一个示例计时集', () async {
      expect(await seed(), isTrue);
      await reload();

      expect(tasks.readAll().length, 3);
      expect(
        tasks.readAll().map((TaskItem task) => task.title).toSet(),
        <String>{'预习', '专注学习', '复盘'},
      );
      expect(groups.readAll().length, 1);
      final TimerGroup group = groups.readAll().single;
      expect(group.title, '学习流程');
      expect(group.taskIds, SampleContent.groupTaskIds);
      expect(AppState.isSampleGroupId(group.id), isTrue);
    });

    test('三项的时长与顺序是 10 / 25 / 5', () async {
      await seed();
      await reload();
      final TimerGroup group = groups.readAll().single;
      final List<TaskItem> members = <TaskItem>[
        for (final String id in group.taskIds) tasks.findById(id)!,
      ];
      expect(
        members.map((TaskItem task) => task.title).toList(),
        <String>['预习', '专注学习', '复盘'],
      );
      expect(
        members.map((TaskItem t) => t.timerConfig.countdownMinutes).toList(),
        <int>[10, 25, 5],
      );
      expect(
        members.every(
          (TaskItem t) => t.timerConfig.mode == TimerMode.countdown,
        ),
        isTrue,
      );
    });

    test('计划、收集箱、专注历史都是空白', () async {
      await seed();
      await reload();
      final SqliteFocusSessionRepository sessions =
          await SqliteFocusSessionRepository.load(database);

      expect(plans.readAll(), isEmpty);
      expect(notes.readAll(), isEmpty);
      expect(sessions.readAll(), isEmpty);
    });

    test('示例内容 id 全部带 sample_ 前缀，界面才认得出', () async {
      await seed();
      await reload();
      expect(
        tasks.readAll().every((TaskItem task) => AppState.isSampleTaskId(task.id)),
        isTrue,
      );
    });
  });

  group('只执行一次', () {
    test('第二次调用什么都不做，不会重复写入', () async {
      await seed();
      await reload();
      expect(await seed(), isFalse);
      await reload();
      expect(tasks.readAll().length, 3);
      expect(groups.readAll().length, 1);
    });

    test('用户删掉示例后再启动，示例不会复活', () async {
      await seed();
      await reload();
      for (final TaskItem task in tasks.readAll()) {
        tasks.delete(task.id);
      }
      for (final TimerGroup group in groups.readAll()) {
        groups.delete(group.id);
      }
      await reload();

      expect(await seed(), isFalse);
      await reload();
      expect(tasks.readAll(), isEmpty);
      expect(groups.readAll(), isEmpty);
    });

    test('清空业务数据（保留标记）后也不会重新播种', () async {
      await seed();
      await database.db.delete('task_timer_configs');
      await database.db.delete('timer_group_items');
      await database.db.delete('tasks');
      await database.db.delete('timer_groups');
      await reload();

      expect(await seed(), isFalse);
      await reload();
      expect(tasks.readAll(), isEmpty);
    });
  });

  group('升级用户', () {
    test('已经有自己的计时项时，不追加示例内容', () async {
      tasks.insert(
        TaskItem(
          id: 'task_own',
          title: '我自己的事',
          createdAt: DateTime(2026, 11, 1, 9),
        ),
      );
      await tasks.flush();

      await seed();
      await reload();
      expect(tasks.readAll().length, 1);
      expect(groups.readAll(), isEmpty);
      expect(await FirstRunSeeder.isNeeded(database), isFalse);
    });

    test('已有计划与收集箱内容不会被改动', () async {
      plans.insert(
        PlanEntry(
          id: 'p1',
          title: '旧计划',
          at: DateTime(2026, 12, 2, 9),
          createdAt: DateTime(2026, 12, 1),
        ),
      );
      notes.insert(
        InboxNote(
          id: 'n1',
          content: '旧笔记',
          createdAt: DateTime(2026, 12, 1),
        ),
      );
      await plans.flush();
      await notes.flush();

      await seed();
      await reload();
      expect(plans.readAll().single.title, '旧计划');
      expect(notes.readAll().single.content, '旧笔记');
    });
  });
}
