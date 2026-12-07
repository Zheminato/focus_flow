import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_plan_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:focus_flow/shared/models/task_item.dart';

/// 待办与计划的解耦：两套数据各管各的，页面与状态都不该互相牵连。
void main() {
  final DateTime today = DateTime(2026, 12, 1, 10);
  final DateTime yesterday = DateTime(2026, 11, 30, 9);

  late AppState state;

  setUp(() {
    state = AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(<TaskItem>[
        TaskItem(
          id: 't_old',
          title: '昨天建的待办',
          createdAt: yesterday,
          quadrant: Quadrant.urgentImportant,
        ),
        TaskItem(
          id: 't_new',
          title: '今天建的待办',
          createdAt: today,
          isDone: true,
        ),
      ]),
      noteRepository: InMemoryNoteRepository(),
      planRepository: InMemoryPlanRepository(<PlanEntry>[
        PlanEntry(
          id: 'p_late',
          title: '晚上跑步',
          at: DateTime(2026, 12, 1, 20),
          createdAt: yesterday,
        ),
        PlanEntry(
          id: 'p_early',
          title: '早上开会',
          at: DateTime(2026, 12, 1, 9),
          note: '带上进度表',
          createdAt: yesterday,
        ),
        PlanEntry(
          id: 'p_tomorrow',
          title: '明天复诊',
          at: DateTime(2026, 12, 2, 15),
          createdAt: yesterday,
        ),
      ]),
      now: today,
    );
  });

  tearDown(() => state.dispose());

  group('待办不绑定日期', () {
    test('昨天创建的待办今天仍在列表里，不会因为跨天消失', () {
      expect(state.tasks.map((TaskItem t) => t.id), <String>['t_new', 't_old']);
    });

    test('最近创建的在最前面，勾完成不会重排列表', () {
      expect(state.tasks.first.id, 't_new');
      state.toggleTask('t_old');
      expect(state.tasks.map((TaskItem t) => t.id), <String>['t_new', 't_old']);
    });

    test('新增待办不带日期参数，并出现在列表最前面', () {
      state.addTask(title: '背单词');
      expect(state.tasks.length, 3);
      expect(state.tasks.first.title, '背单词');
    });

    test('计时项没有完成计数，状态切换也不会影响计划统计', () {
      final int donePlans = state.donePlanCount;
      state.toggleTask('t_new');
      expect(state.taskById('t_new')!.isDone, isFalse);
      expect(state.donePlanCount, donePlans);
    });
  });

  group('计划独立于待办', () {
    test('计划按日期过滤并按时间排序', () {
      final List<PlanEntry> plans = state.plansOn(today);
      expect(plans.map((PlanEntry p) => p.id), <String>['p_early', 'p_late']);
    });

    test('别的日期不会被算进来', () {
      expect(
        state.plansOn(DateTime(2026, 12, 2)).map((PlanEntry p) => p.id),
        <String>['p_tomorrow'],
      );
    });

    test('hasPlansOn 只对有计划的那天为真', () {
      expect(state.hasPlansOn(today), isTrue);
      expect(state.hasPlansOn(DateTime(2026, 12, 2)), isTrue);
      expect(state.hasPlansOn(DateTime(2026, 12, 3)), isFalse);
    });

    test('删除待办不影响计划', () {
      final int planCountBefore = state.planCount;
      expect(state.deleteTask('t_old'), isTrue);
      expect(state.planCount, planCountBefore);
      expect(state.plansOn(today).length, 2);
    });

    test('删除计划不影响待办', () {
      final int taskCountBefore = state.tasks.length;
      expect(state.deletePlan('p_early'), isTrue);
      expect(state.tasks.length, taskCountBefore);
      expect(state.plansOn(today).map((PlanEntry p) => p.id), <String>['p_late']);
    });

    test('新增计划后立刻出现在当天列表', () {
      expect(
        state.addPlan(title: '下午喝茶', at: DateTime(2026, 12, 1, 15)),
        isTrue,
      );
      expect(
        state.plansOn(today).map((PlanEntry p) => p.title),
        contains('下午喝茶'),
      );
    });

    test('空白计划标题不会被创建', () {
      final int before = state.planCount;
      expect(state.addPlan(title: '   ', at: today), isFalse);
      expect(state.planCount, before);
    });

    test('编辑计划只覆盖传入的字段', () {
      final PlanEntry before = state.plansOn(today).first;
      expect(state.updatePlan(before.id, title: '早上开会（改）'), isTrue);

      final PlanEntry after = state.plansOn(today).first;
      expect(after.id, before.id);
      expect(after.title, '早上开会（改）');
      expect(after.at, before.at);
      expect(after.note, before.note);
      expect(after.createdAt, before.createdAt);
    });

    test('编辑成空标题会被拒绝', () {
      expect(state.updatePlan('p_early', title: '  '), isFalse);
      expect(state.plansOn(today).first.title, '早上开会');
    });

    test('改日期后从原来那天消失、出现在新那天', () {
      expect(state.updatePlan('p_early', at: DateTime(2026, 12, 5, 8)), isTrue);
      expect(
        state.plansOn(today).map((PlanEntry p) => p.id),
        <String>['p_late'],
      );
      expect(
        state.plansOn(DateTime(2026, 12, 5)).map((PlanEntry p) => p.id),
        <String>['p_early'],
      );
    });
  });

  group('PlanEntry 序列化', () {
    test('往返后字段一致', () {
      final PlanEntry plan = PlanEntry(
        id: 'p1',
        title: '牙科复诊',
        at: DateTime(2026, 12, 1, 15, 30),
        note: '带医保卡',
        createdAt: DateTime(2026, 11, 28, 9),
      );
      expect(
        PlanEntry.fromJson(jsonDecode(jsonEncode(plan.toJson()))),
        plan,
      );
    });

    test('缺 id / 时间非法 / 不是 Map 都返回 null', () {
      expect(PlanEntry.fromJson(<String, Object?>{'title': 'x'}), isNull);
      expect(
        PlanEntry.fromJson(<String, Object?>{
          'id': 'a',
          'title': 'x',
          'at': '不是日期',
        }),
        isNull,
      );
      expect(PlanEntry.fromJson('xxx'), isNull);
    });

    test('缺 note 与 createdAt 时给出安全默认值', () {
      final PlanEntry? plan = PlanEntry.fromJson(<String, Object?>{
        'id': 'a',
        'title': '晨会',
        'at': '2026-12-01T09:30:00.000',
      });
      expect(plan, isNotNull);
      expect(plan!.note, '');
      expect(plan.createdAt, plan.at);
    });
  });
}
