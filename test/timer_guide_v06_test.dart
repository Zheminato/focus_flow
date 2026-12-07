import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_plan_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_timer_group_repository.dart';
import 'package:focus_flow/shared/models/task_item.dart';

/// V0.6.0 计时页首次引导：只出现一次、能被叫回来、不影响业务数据。
void main() {
  const String sampleId = 'sample_task_preview';

  AppState buildState({List<TaskItem> tasks = const <TaskItem>[]}) {
    return AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(<TaskItem>[...tasks]),
      noteRepository: InMemoryNoteRepository(),
      planRepository: InMemoryPlanRepository(),
      timerGroupRepository: InMemoryTimerGroupRepository(),
      now: DateTime(2026, 12, 2, 9),
    );
  }

  TaskItem ownTask(String id) => TaskItem(
    id: id,
    title: '我自己的计时项',
    createdAt: DateTime(2026, 12, 1, 9),
  );

  TaskItem sampleTask() => TaskItem(
    id: sampleId,
    title: '预习',
    createdAt: DateTime(2026, 1, 1, 8),
  );

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('全新安装', () {
    test('没有任何记录时显示引导', () async {
      final AppState state = buildState();
      addTearDown(state.dispose);
      await state.loadGuideState();

      expect(state.shouldShowGuide, isTrue);
      expect(state.guideDone, isFalse);
    });

    test('只有示例内容时仍然显示引导', () async {
      final AppState state = buildState(tasks: <TaskItem>[sampleTask()]);
      addTearDown(state.dispose);
      await state.loadGuideState();

      expect(state.hasUserTasks, isFalse);
      expect(state.shouldShowGuide, isTrue);
    });

    test('点「知道了」后不再出现，并且记住这个选择', () async {
      final AppState first = buildState();
      addTearDown(first.dispose);
      await first.loadGuideState();
      first.dismissGuide();
      expect(first.shouldShowGuide, isFalse);
      // 落盘是异步串行的，重启断言前先等它写完
      await first.flushGuideState();

      // 重启：读的是同一条偏好
      final AppState restarted = buildState();
      addTearDown(restarted.dispose);
      await restarted.loadGuideState();
      expect(restarted.shouldShowGuide, isFalse);
    });

    test('建了第一条自己的计时项就自动隐藏，无需手动关闭', () async {
      final AppState state = buildState();
      addTearDown(state.dispose);
      await state.loadGuideState();
      expect(state.shouldShowGuide, isTrue);

      state.addTask(title: '背单词');
      expect(state.hasUserTasks, isTrue);
      expect(state.shouldShowGuide, isFalse);
    });
  });

  group('老用户', () {
    test('库里已有自己的计时项时视为已完成，不打扰', () async {
      final AppState state = buildState(tasks: <TaskItem>[ownTask('t1')]);
      addTearDown(state.dispose);
      await state.loadGuideState();

      expect(state.shouldShowGuide, isFalse);
      // 顺手把结论落盘，下次不用再推断
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(AppState.guideDonePrefsKey), isTrue);
    });

    test('main() 传入的已知 id 优先于仓储快照', () async {
      final AppState state = buildState();
      addTearDown(state.dispose);
      await state.loadGuideState(knownTaskIds: <String>['task_real']);

      expect(state.shouldShowGuide, isFalse);
    });

    test('升级用户不会被补写示例内容（只判断，不写数据）', () async {
      final AppState state = buildState(tasks: <TaskItem>[ownTask('t1')]);
      addTearDown(state.dispose);
      await state.loadGuideState();

      expect(state.tasks.length, 1);
      expect(state.tasks.single.title, '我自己的计时项');
    });
  });

  group('重新查看', () {
    test('从设置页叫回来之后又能看到，再关闭再消失', () async {
      final AppState state = buildState();
      addTearDown(state.dispose);
      await state.loadGuideState();
      state.dismissGuide();
      expect(state.shouldShowGuide, isFalse);

      state.reopenGuide();
      expect(state.shouldShowGuide, isTrue);

      state.dismissGuide();
      expect(state.shouldShowGuide, isFalse);
    });

    test('重新查看不会改动任何业务数据', () async {
      final AppState state = buildState(tasks: <TaskItem>[ownTask('t1')]);
      addTearDown(state.dispose);
      await state.loadGuideState();
      final int before = state.tasks.length;

      state.reopenGuide();
      state.dismissGuide();

      expect(state.tasks.length, before);
      expect(state.notes, isEmpty);
    });
  });
}
