import 'package:flutter_test/flutter_test.dart';

import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:focus_flow/shared/models/task_item.dart';

void main() {
  final DateTime today = DateTime(2026, 12, 1);

  late AppState state;

  setUp(() {
    state = AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(<TaskItem>[
        TaskItem(
          id: 't1',
          title: '写周报',
          createdAt: DateTime(2026, 12, 1, 9),
          quadrant: Quadrant.urgentImportant,
          tag: '工作',
        ),
        TaskItem(
          id: 't2',
          title: '读书',
          createdAt: DateTime(2026, 12, 1, 14),
          tag: '学习',
          isDone: true,
        ),
      ]),
      noteRepository: InMemoryNoteRepository(),
      now: today,
    );
  });

  tearDown(() => state.dispose());

  group('待办增删改', () {
    test('新增任务后立即出现在列表中', () {
      state.addTask(title: '买咖啡豆');
      expect(state.tasks, hasLength(3));
      expect(
        state.tasks.any((TaskItem task) => task.title == '买咖啡豆'),
        isTrue,
      );
    });

    test('空白标题不会被创建', () {
      state.addTask(title: '   ');
      expect(state.tasks, hasLength(2));
    });

    test('编辑标题：不改 id、不改象限、不改完成状态', () {
      final TaskItem before = state.taskById('t2')!;
      expect(state.updateTaskTitle('t2', '读书 30 页'), isTrue);

      final TaskItem after = state.taskById('t2')!;
      expect(after.title, '读书 30 页');
      expect(after.id, before.id);
      expect(after.quadrant, before.quadrant);
      expect(after.isDone, before.isDone, reason: '编辑不应影响完成状态');
      expect(after.createdAt, before.createdAt);
    });

    test('编辑不存在的任务返回 false', () {
      expect(state.updateTaskTitle('missing', '随便'), isFalse);
    });

    test('编辑为空标题会被拒绝，原值保留', () {
      expect(state.updateTaskTitle('t1', '  '), isFalse);
      expect(state.taskById('t1')!.title, '写周报');
    });

    test('删除任务后列表更新', () {
      expect(state.deleteTask('t1'), isTrue);
      expect(state.taskById('t1'), isNull);
      expect(state.tasks, hasLength(1));
    });

    test('删除不存在的任务返回 false', () {
      expect(state.deleteTask('missing'), isFalse);
    });

    test('完成与取消完成来回切换，状态口径一致', () {
      expect(state.taskById('t1')!.isDone, isFalse);
      expect(state.toggleTask('t1'), isTrue);
      expect(state.taskById('t1')!.isDone, isTrue);
      expect(state.toggleTask('t1'), isFalse);
      expect(state.taskById('t1')!.isDone, isFalse);
    });

    test('把任务标成完成不会新增一条任务', () {
      final int before = state.tasks.length;
      state.toggleTask('t1');
      expect(state.tasks, hasLength(before));
    });
  });

  group('专注记录', () {
    test('记录一次专注后今日时长增加', () {
      final int before = state.todayFocusMinutes;
      state.recordFocusSession(
        minutes: 25,
        category: '工作',
        // 固定到当天上午，避免「现在正好跨午夜」把记录拆到两天
        startedAt: DateTime(2026, 12, 1, 9),
      );
      expect(state.todayFocusMinutes, before + 25);
    });

    test('分钟数非法时不记录', () {
      final int before = state.todayFocusMinutes;
      state.recordFocusSession(minutes: 0);
      state.recordFocusSession(minutes: -5);
      expect(state.todayFocusMinutes, before);
    });
  });
}
