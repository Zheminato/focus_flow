import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_timer_group_repository.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/data/timer_state_store.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/features/timer/domain/timer_status.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:focus_flow/shared/models/task_timer_config.dart';
import 'package:focus_flow/shared/models/timer_group.dart';

import 'support/fake_clock.dart';

TaskItem _task(
  String id, {
  TaskTimerConfig config = const TaskTimerConfig(),
}) {
  return TaskItem(
    id: id,
    title: '计时项 $id',
    createdAt: DateTime(2026, 12, 1, 8),
    timerConfig: config,
  );
}

void main() {
  final DateTime today = DateTime(2026, 12, 1, 9);

  group('TimerGroup 模型', () {
    test('JSON 往返保留成员顺序', () {
      final TimerGroup group = TimerGroup(
        id: 'g1',
        title: '上午两件事',
        taskIds: const <String>['t02', 't01'],
        createdAt: today,
      );
      final Object? json = jsonDecode(jsonEncode(group.toJson()));
      final TimerGroup? restored = TimerGroup.fromJson(json);
      expect(restored, isNotNull);
      expect(restored!.id, 'g1');
      expect(restored.title, '上午两件事');
      expect(restored.taskIds, <String>['t02', 't01']);
    });

    test('缺字段与坏数据返回 null', () {
      expect(TimerGroup.fromJson(null), isNull);
      expect(TimerGroup.fromJson(<String, Object?>{'id': 'g'}), isNull);
      expect(
        TimerGroup.fromJson(<String, Object?>{
          'id': '',
          'title': '空 id',
          'createdAt': today.toIso8601String(),
        }),
        isNull,
      );
      expect(
        TimerGroup.fromJson(<String, Object?>{
          'id': 'g',
          'title': '时间坏了',
          'createdAt': 'not-a-date',
        }),
        isNull,
      );
    });

    test('缺 taskIds 回落空组，坏数据与空串被清掉、重复项保留', () {
      final TimerGroup? group = TimerGroup.fromJson(<String, Object?>{
        'id': 'g',
        'title': '空组',
        'createdAt': today.toIso8601String(),
      });
      expect(group!.taskIds, isEmpty);

      final TimerGroup? dirty = TimerGroup.fromJson(<String, Object?>{
        'id': 'g2',
        'title': '脏数据',
        'createdAt': today.toIso8601String(),
        'taskIds': <Object?>['a', '', 'a', 3, 'b'],
      });
      // V0.6.0 起一组里允许重复引用同一个计时项（同一项跑两轮），
      // 所以这里只清掉空串与非字符串，不再去重。
      expect(dirty!.taskIds, <String>['a', 'a', 'b']);
    });

    test('copyWith 可以改名字与顺序，不改 id 与创建时间', () {
      final TimerGroup group = TimerGroup(
        id: 'g',
        title: '旧名字',
        taskIds: const <String>['a', 'b'],
        createdAt: today,
      );
      final TimerGroup changed = group.copyWith(
        title: '新名字',
        taskIds: const <String>['b', 'a'],
      );
      expect(changed.id, 'g');
      expect(changed.title, '新名字');
      expect(changed.taskIds, <String>['b', 'a']);
      expect(changed.createdAt, today);
    });
  });

  group('AppState 的计时集', () {
    late AppState state;

    setUp(() {
      state = AppState.withRepositories(
        taskRepository: InMemoryTaskRepository(<TaskItem>[
          _task('t1'),
          _task('t2'),
          _task('t3'),
        ]),
        noteRepository: InMemoryNoteRepository(),
        timerGroupRepository: InMemoryTimerGroupRepository(<TimerGroup>[
          TimerGroup(
            id: 'g1',
            title: '第一组',
            taskIds: const <String>['t1', 't2'],
            createdAt: today,
          ),
          TimerGroup(
            id: 'g2',
            title: '第二组',
            taskIds: const <String>['t3'],
            createdAt: today.add(const Duration(minutes: 1)),
          ),
        ]),
        now: today,
      );
    });

    tearDown(() => state.dispose());

    test('最近创建的排最上面，成员按组内顺序返回', () {
      expect(
        state.timerGroups.map((TimerGroup g) => g.id),
        <String>['g2', 'g1'],
      );
      expect(
        state.tasksInGroup(state.timerGroupById('g1')!).map(
          (TaskItem t) => t.id,
        ),
        <String>['t1', 't2'],
      );
    });

    test('新增、改名、调整顺序都走同一份数据', () {
      expect(
        state.addTimerGroup(
          title: '  晚间复习  ',
          taskIds: const <String>['t2', 't1', 't2', ''],
        ),
        isTrue,
      );
      final TimerGroup created = state.timerGroups.first;
      expect(created.title, '晚间复习');
      // 空串丢掉，重复的 t2 保留：一组里可以放两次同一个计时项
      expect(created.taskIds, <String>['t2', 't1', 't2']);

      expect(
        state.updateTimerGroup(
          created.id,
          title: '换个名字',
          taskIds: const <String>['t1', 't2'],
        ),
        isTrue,
      );
      final TimerGroup? changed = state.timerGroupById(created.id);
      expect(changed!.title, '换个名字');
      expect(changed.taskIds, <String>['t1', 't2']);
    });

    test('空标题与不存在的 id 被拒绝', () {
      expect(state.addTimerGroup(title: '   '), isFalse);
      expect(state.updateTimerGroup('missing', title: '新名'), isFalse);
      expect(state.updateTimerGroup('g1', title: ' '), isFalse);
      expect(state.deleteTimerGroup('missing'), isFalse);
    });

    test('组内引用已删除的计时项时自动跳过', () {
      state.updateTimerGroup('g1', taskIds: const <String>['t1', 'gone', 't2']);
      expect(
        state.tasksInGroup(state.timerGroupById('g1')!).map(
          (TaskItem t) => t.id,
        ),
        <String>['t1', 't2'],
      );
    });

    test('删除计时项会把它从所有计时集里摘掉', () {
      expect(state.deleteTask('t1'), isTrue);
      expect(
        state.timerGroupById('g1')!.taskIds,
        <String>['t2'],
        reason: '不能留下永远跑不到的悬空项',
      );
    });

    test('删除计时集不影响计时项', () {
      expect(state.deleteTimerGroup('g1'), isTrue);
      expect(state.timerGroupById('g1'), isNull);
      expect(state.tasks, hasLength(3));
    });
  });

  group('计时集连续执行', () {
    late FakeClock clock;
    late TimerController controller;

    final TaskTimerConfig oneMinute = const TaskTimerConfig(
      mode: TimerMode.countdown,
      countdownMinutes: 1,
    );
    final List<TaskItem> tasks = <TaskItem>[
      _task('a', config: oneMinute),
      _task('b', config: oneMinute),
    ];

    setUp(() {
      clock = FakeClock(today);
      controller = TimerController(clock: clock);
    });

    tearDown(() => controller.dispose());

    test('按保存的顺序一项接一项跑，最后一项停在完成态', () {
      expect(
        controller.startGroup(id: 'g', title: '一组', tasks: tasks),
        isTrue,
      );
      expect(controller.hasGroupRun, isTrue);
      expect(controller.groupRunPosition, 1);
      expect(controller.groupRunTotal, 2);
      expect(controller.groupRunId, 'g');
      expect(controller.state.taskId, 'a');
      expect(controller.status, TimerStatus.running);

      // 第一项到点：自动接上第二项
      clock.advance(const Duration(minutes: 2));
      controller.sync();
      expect(controller.groupRunPosition, 2);
      expect(controller.state.taskId, 'b');
      expect(controller.status, TimerStatus.running);

      // 第二项到点：整组结束
      clock.advance(const Duration(minutes: 2));
      controller.sync();
      expect(controller.hasGroupRun, isFalse);
      expect(controller.state.taskId, 'b');
      expect(controller.status, TimerStatus.finished);
    });

    test('计时进行中不能开始另一组', () {
      expect(
        controller.startGroup(id: 'g', title: '一组', tasks: tasks),
        isTrue,
      );
      expect(
        controller.startGroup(id: 'g2', title: '另一组', tasks: tasks),
        isFalse,
      );
      expect(controller.groupRunId, 'g');
    });

    test('退出这一组后不再自动接下一项', () {
      controller.startGroup(id: 'g', title: '一组', tasks: tasks);
      controller.stopGroup();

      clock.advance(const Duration(minutes: 2));
      controller.sync();

      expect(controller.hasGroupRun, isFalse);
      expect(controller.status, TimerStatus.finished);
      expect(controller.state.taskId, 'a');
    });

    test('重置等同于放弃整组', () {
      controller.startGroup(id: 'g', title: '一组', tasks: tasks);
      controller.reset();
      expect(controller.hasGroupRun, isFalse);
      expect(controller.status, TimerStatus.idle);
    });

    test('正计时点「结束本次」也会接上下一项', () {
      final List<TaskItem> stopwatchTasks = <TaskItem>[_task('a'), _task('b')];
      controller.startGroup(
        id: 'g',
        title: '一组',
        tasks: stopwatchTasks,
      );

      clock.advance(const Duration(seconds: 90));
      controller.finish();

      expect(controller.groupRunPosition, 2);
      expect(controller.state.taskId, 'b');
      expect(controller.status, TimerStatus.running);
    });

    test('空组不能开始', () {
      expect(
        controller.startGroup(
          id: 'g',
          title: '空组',
          tasks: const <TaskItem>[],
        ),
        isFalse,
      );
      expect(controller.hasGroupRun, isFalse);
    });
  });

  group('计时集进度持久化', () {
    late FakeClock clock;
    late InMemoryTimerStateStore store;

    final TaskTimerConfig oneMinute = const TaskTimerConfig(
      mode: TimerMode.countdown,
      countdownMinutes: 1,
    );
    final List<TaskItem> tasks = <TaskItem>[
      _task('a', config: oneMinute),
      _task('b', config: oneMinute),
    ];

    setUp(() {
      clock = FakeClock(today);
      store = InMemoryTimerStateStore();
    });

    test('重启后接回原来的位置，而不是从头再跑', () async {
      final TimerController first = TimerController(
        clock: clock,
        store: store,
      );
      expect(
        first.startGroup(id: 'g', title: '一组', tasks: tasks),
        isTrue,
      );

      clock.advance(const Duration(minutes: 2));
      first.sync();
      expect(first.groupRunPosition, 2);
      await first.flush();
      first.dispose();

      final TimerController second = TimerController(
        clock: clock,
        store: store,
      );
      await second.restore();
      expect(second.hasGroupRun, isTrue);
      expect(second.groupRunId, 'g');
      expect(second.groupRunTitle, '一组');
      expect(second.groupRunPosition, 2);
      expect(second.groupRunTotal, 2);
      expect(second.groupRunTaskId, 'b');
      expect(second.state.taskId, 'b');
      second.dispose();
    });

    test('后台期间跑完一项，恢复时自动接上下一项', () async {
      final TimerController first = TimerController(
        clock: clock,
        store: store,
      );
      first.startGroup(id: 'g', title: '一组', tasks: tasks);
      await first.flush();
      first.dispose();

      clock.advance(const Duration(minutes: 2));
      final TimerController second = TimerController(
        clock: clock,
        store: store,
      );
      await second.restore();
      expect(second.groupRunPosition, 2);
      expect(second.state.taskId, 'b');
      expect(second.status, TimerStatus.running);
      second.dispose();
    });

    test('退出与整组结束后落盘的队列被清掉', () async {
      final TimerController first = TimerController(
        clock: clock,
        store: store,
      );
      first.startGroup(id: 'g', title: '一组', tasks: tasks);
      first.stopGroup();
      await first.flush();
      expect(store.data![TimerController.groupRunKey], isNull);
      first.dispose();

      final TimerController second = TimerController(
        clock: clock,
        store: store,
      );
      await second.restore();
      expect(second.hasGroupRun, isFalse);
      second.dispose();
    });

    test('队列数据损坏时静默丢弃，计时本身照常恢复', () async {
      final TimerController first = TimerController(
        clock: clock,
        store: store,
      );
      first.startGroup(id: 'g', title: '一组', tasks: tasks);
      await first.flush();
      first.dispose();

      store.data![TimerController.groupRunKey] = <String, Object?>{
        'id': 'g',
        'title': '一组',
        'index': 9,
        'tasks': <Object?>[<String, Object?>{'bad': 'entry'}],
      };

      final TimerController second = TimerController(
        clock: clock,
        store: store,
      );
      await second.restore();
      expect(second.hasGroupRun, isFalse);
      expect(second.state.taskId, 'a');
      expect(second.status, TimerStatus.running);
      second.dispose();
    });
  });
}
