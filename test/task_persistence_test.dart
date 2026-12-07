import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/repositories/prefs_note_repository.dart';
import 'package:focus_flow/data/repositories/prefs_task_repository.dart';
import 'package:focus_flow/data/storage/json_store.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/inbox_note.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:focus_flow/shared/models/task_timer_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

TaskItem _task(
  String id, {
  String title = '写点东西',
  TaskTimerConfig config = const TaskTimerConfig(),
}) {
  return TaskItem(
    id: id,
    title: title,
    createdAt: DateTime(2026, 12, 1, 9),
    quadrant: Quadrant.urgentImportant,
    tag: '学习',
    timerConfig: config,
  );
}

Future<SharedPreferences> _prefs() => SharedPreferences.getInstance();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('TaskItem 序列化', () {
    test('往返后字段一致（含计时配置）', () {
      final TaskItem task = _task(
        'task_1',
        title: '高数',
        config: const TaskTimerConfig(
          mode: TimerMode.pomodoro,
          focusMinutes: 45,
          targetFocusRounds: 2,
        ),
      );
      final TaskItem? restored = TaskItem.fromJson(jsonDecode(jsonEncode(task.toJson())));
      expect(restored, task);
    });

    test('老版本数据没有 timerConfig 时按正计时读上来', () {
      final TaskItem? task = TaskItem.fromJson(<String, Object?>{
        'id': 'old_1',
        'title': 'V0.3 的任务',
        'scheduledAt': '2026-11-30T10:00:00.000',
        'quadrant': 'importantNotUrgent',
        'tag': '计划',
        'isDone': false,
      });
      expect(task, isNotNull);
      // 老数据里的 scheduledAt 被当作创建时间读上来，不丢数据
      expect(task!.createdAt, DateTime.parse('2026-11-30T10:00:00.000'));
      expect(task.timerConfig.mode, TimerMode.stopwatch);
      expect(task.timerConfig.isDefault, isTrue);
    });

    test('缺 id / 日期非法 / 不是 Map 都返回 null', () {
      expect(TaskItem.fromJson(<String, Object?>{'title': 'x'}), isNull);
      expect(
        TaskItem.fromJson(<String, Object?>{
          'id': 'a',
          'title': 'x',
          'scheduledAt': '不是日期',
        }),
        isNull,
      );
      expect(TaskItem.fromJson('xxx'), isNull);
    });

    test('未知象限名回落到重要不紧急', () {
      final TaskItem? task = TaskItem.fromJson(<String, Object?>{
        'id': 'a',
        'title': 'x',
        'scheduledAt': '2026-12-01T09:00:00.000',
        'quadrant': '不存在',
      });
      expect(task!.quadrant, Quadrant.importantNotUrgent);
    });
  });

  group('JsonListStore', () {
    test('写入后带上 schemaVersion', () async {
      final JsonListStore<TaskItem> store = JsonListStore<TaskItem>(
        key: StorageKeys.tasks,
        toJson: (TaskItem value) => value.toJson(),
        fromJson: TaskItem.fromJson,
      );
      store.write(<TaskItem>[_task('a')]);
      await store.flush();

      final SharedPreferences prefs = await _prefs();
      final Map<String, dynamic> raw =
          jsonDecode(prefs.getString(StorageKeys.tasks)!) as Map<String, dynamic>;
      expect(raw['schemaVersion'], kCurrentSchemaVersion);
      expect(raw['items'], isA<List<dynamic>>());
    });

    test('没有数据时返回 null', () async {
      final JsonListStore<TaskItem> store = JsonListStore<TaskItem>(
        key: StorageKeys.tasks,
        toJson: (TaskItem value) => value.toJson(),
        fromJson: TaskItem.fromJson,
      );
      expect(await store.read(), isNull);
    });

    test('JSON 整体损坏时返回 null 而不是抛异常', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        StorageKeys.tasks: '{这不是 JSON',
      });
      final JsonListStore<TaskItem> store = JsonListStore<TaskItem>(
        key: StorageKeys.tasks,
        toJson: (TaskItem value) => value.toJson(),
        fromJson: TaskItem.fromJson,
      );
      expect(await store.read(), isNull);
    });

    test('单条坏数据被跳过，其余照常读出', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        StorageKeys.tasks: jsonEncode(<String, Object?>{
          'schemaVersion': 2,
          'items': <Object?>[
            _task('ok_1').toJson(),
            <String, Object?>{'title': '缺 id'},
            _task('ok_2').toJson(),
          ],
        }),
      });
      final JsonListStore<TaskItem> store = JsonListStore<TaskItem>(
        key: StorageKeys.tasks,
        toJson: (TaskItem value) => value.toJson(),
        fromJson: TaskItem.fromJson,
      );
      final List<TaskItem>? tasks = await store.read();
      expect(tasks, isNotNull);
      expect(tasks!.map((TaskItem t) => t.id), <String>['ok_1', 'ok_2']);
    });
  });

  group('PrefsTaskRepository', () {
    test('首次装配写入 seed，第二次读到同一批数据', () async {
      final PrefsTaskRepository first = await PrefsTaskRepository.load(
        seed: () => <TaskItem>[_task('seed_1'), _task('seed_2')],
      );
      expect(first.readAll().length, 2);
      await first.flush();

      final PrefsTaskRepository second = await PrefsTaskRepository.load(
        seed: () => <TaskItem>[_task('不该出现')],
      );
      expect(second.readAll().map((TaskItem t) => t.id), <String>['seed_1', 'seed_2']);
    });

    test('新增 / 修改 / 删除都会落盘', () async {
      final PrefsTaskRepository repo = await PrefsTaskRepository.load(
        seed: () => <TaskItem>[_task('a', title: '原名字')],
      );
      repo.insert(_task('b', title: '新任务'));
      repo.update(_task('a', title: '改过的名字'));
      await repo.flush();

      final PrefsTaskRepository reloaded = await PrefsTaskRepository.load(
        seed: () => <TaskItem>[],
      );
      expect(reloaded.readAll().length, 2);
      expect(reloaded.findById('a')!.title, '改过的名字');
      expect(reloaded.findById('b')!.title, '新任务');

      expect(reloaded.delete('b'), isTrue);
      expect(reloaded.delete('b'), isFalse);
      await reloaded.flush();

      final PrefsTaskRepository third = await PrefsTaskRepository.load(
        seed: () => <TaskItem>[],
      );
      expect(third.readAll().map((TaskItem t) => t.id), <String>['a']);
    });

    test('全部删空后重启不会把演示数据重新插回来', () async {
      final PrefsTaskRepository repo = await PrefsTaskRepository.load(
        seed: () => <TaskItem>[_task('only')],
      );
      repo.delete('only');
      await repo.flush();

      final PrefsTaskRepository reloaded = await PrefsTaskRepository.load(
        seed: () => <TaskItem>[_task('演示数据')],
      );
      expect(reloaded.readAll(), isEmpty);
    });

    test('本地数据损坏时回落 seed 且不抛异常', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        StorageKeys.tasks: '坏掉的内容',
      });
      final PrefsTaskRepository repo = await PrefsTaskRepository.load(
        seed: () => <TaskItem>[_task('fallback')],
      );
      expect(repo.readAll().map((TaskItem t) => t.id), <String>['fallback']);
    });
  });

  group('PrefsNoteRepository', () {
    test('新增与修改都能持久化', () async {
      final PrefsNoteRepository repo = await PrefsNoteRepository.load(
        seed: () => <InboxNote>[
          InboxNote(id: 'n1', content: '原来的想法', createdAt: DateTime(2026, 12, 1, 8)),
        ],
      );
      repo.update(
        InboxNote(id: 'n1', content: '改过的想法', createdAt: DateTime(2026, 12, 1, 8)),
      );
      repo.insert(InboxNote(id: 'n2', content: '新想法', createdAt: DateTime(2026, 12, 1, 9)));
      await repo.flush();

      final PrefsNoteRepository reloaded =
          await PrefsNoteRepository.load(seed: () => <InboxNote>[]);
      expect(reloaded.findById('n1')!.content, '改过的想法');
      expect(reloaded.readAll().length, 2);
    });

    test('收集内容序列化往返一致', () {
      final InboxNote note =
          InboxNote(id: 'n1', content: '想学做意面酱', createdAt: DateTime(2026, 12, 1, 18, 49), category: '想法');
      expect(InboxNote.fromJson(jsonDecode(jsonEncode(note.toJson()))), note);
    });
  });
}
