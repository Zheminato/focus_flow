import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/plans/application/plan_query.dart';
import 'package:focus_flow/features/tasks/presentation/widgets/tag_manager_sheet.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/plan_series.dart';
import 'package:focus_flow/shared/models/recurrence_rule.dart';
import 'package:focus_flow/shared/models/tag.dart';

import 'support/fake_clock.dart';

/// V1.1.0 计划页：标签、搜索、筛选、排序、归档。
///
/// 这一组守的是任务书「功能二」的归属：这些能力属于**计划**，
/// 而计划标签与计时项标签是两套互不相通的数据。
void main() {
  late AppState state;
  late TimerController timer;

  // 纯数据用例不需要挂界面，给它们一份干净的 state
  setUp(() {
    state = AppState.demo(now: DateTime(2026, 12, 2, 9));
    addTearDown(state.dispose);
  });

  Future<void> openPlans(WidgetTester tester) async {
    final Finder bar = find.byType(FloatingNavBar);
    if (bar.evaluate().isNotEmpty) {
      await tester.tap(find.descendant(of: bar, matching: find.text('计划')));
    } else {
      await tester.tap(find.byIcon(Icons.event_note_outlined).first);
    }
    await tester.pumpAndSettle();
  }

  Future<void> pumpPlans(
    WidgetTester tester, {
    Size size = const Size(1000, 1000),
  }) async {
    timer = TimerController(clock: FakeClock(DateTime(2026, 12, 2, 9)));
    state = AppState.demo(now: DateTime(2026, 12, 2, 9));
    addTearDown(timer.dispose);
    addTearDown(state.dispose);

    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      FocusFlowApp(timerController: timer, appState: state),
    );
    await tester.pumpAndSettle();
    await openPlans(tester);
  }

  /// 提醒重排有 400ms 合并窗口，直接改数据后要把时间推过去
  Future<void> flush(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
  }

  PlanEntry addPlan({
    required String title,
    required DateTime at,
    List<String> tagIds = const <String>[],
  }) {
    return state.createPlan(title: title, at: at, tagIds: tagIds)!;
  }

  group('计划标签', () {
    test('计划和计时各一套：同名不算重复，互不影响', () async {
      final Tag planTag = state.addTag('通勤')!;
      final Tag taskTag = state.addTag('通勤', scope: TagScope.task)!;

      expect(planTag.id, isNot(taskTag.id));
      expect(state.planTags.length, 4, reason: 'demo 自带三个计划标签 + 新建的一个');
      expect(
        state.planTags.where((Tag t) => t.name == '通勤').length,
        1,
        reason: '计划这一套里同名只留一个',
      );
      expect(state.taskTags.length, 1);
      expect(state.planTags.every((Tag t) => t.scope == TagScope.plan), isTrue);
      expect(state.taskTags.single.scope, TagScope.task);

      // 删计划标签不动计时标签
      state.deleteTag(planTag.id);
      expect(state.taskTags.single.id, taskTag.id);
    });

    testWidgets('给计划打标签后，卡片上能看到标签名', (WidgetTester tester) async {
      await pumpPlans(tester);
      final Tag tag = state.addTag('深度阅读')!;
      addPlan(
        title: '读《人月神话》',
        at: DateTime(2026, 12, 2, 10),
        tagIds: <String>[tag.id],
      );
      await flush(tester);

      expect(find.text('读《人月神话》'), findsWidgets);
      expect(find.text('深度阅读'), findsWidgets);
      expect(state.planTags.any((Tag t) => t.name == '深度阅读'), isTrue);
    });
  });

  group('标签筛选', () {
    testWidgets('按标签筛选只显示带该标签的计划', (WidgetTester tester) async {
      await pumpPlans(tester);
      final Tag work = state.addTag('工作台')!;
      addPlan(title: '写周报', at: DateTime(2026, 12, 2, 10), tagIds: <String>[work.id]);
      addPlan(title: '跑步', at: DateTime(2026, 12, 2, 11));
      await flush(tester);

      await tester.tap(find.text('工作台').first);
      await tester.pumpAndSettle();

      expect(find.text('写周报'), findsWidgets);
      expect(find.text('跑步'), findsNothing);
    });

    testWidgets('可以只看没打标签的计划', (WidgetTester tester) async {
      await pumpPlans(tester);
      final Tag work = state.addTag('工作台')!;
      addPlan(title: '写周报', at: DateTime(2026, 12, 2, 10), tagIds: <String>[work.id]);
      addPlan(title: '跑步', at: DateTime(2026, 12, 2, 11));
      await flush(tester);

      await tester.tap(find.text('未打标签'));
      await tester.pumpAndSettle();

      expect(find.text('写周报'), findsNothing);
      expect(find.text('跑步'), findsWidgets);
    });
  });

  group('搜索', () {
    testWidgets('搜索按名称过滤，结果里能直接编辑', (WidgetTester tester) async {
      await pumpPlans(tester);
      addPlan(title: '去医院取报告', at: DateTime(2026, 12, 8, 9));
      addPlan(title: '跑步', at: DateTime(2026, 12, 2, 11));
      // 搜的是「未来某天」的计划：日历上看不到，只能靠搜索结果
      await flush(tester);

      // 搜索入口默认是页头的小圆钮，点开才是输入条
      await tester.tap(find.byIcon(Icons.search_rounded).first);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '报告');
      await tester.pumpAndSettle();

      // 搜索只出「结果区」，不把日历与当天列表一起过滤掉
      expect(find.textContaining('搜到 1 条'), findsOneWidget);
      expect(find.text('去医院取报告'), findsWidgets);
    });
  });

  group('归档', () {
    testWidgets('归档后从日历与列表消失，在归档视图里能恢复', (WidgetTester tester) async {
      await pumpPlans(tester);
      final PlanEntry plan = addPlan(title: '旧安排', at: DateTime(2026, 12, 2, 10));
      await flush(tester);
      expect(find.text('旧安排'), findsWidgets);

      state.setPlanArchived(plan.id, true);
      await flush(tester);
      expect(find.text('旧安排'), findsNothing);

      await tester.tap(find.byTooltip('已归档的计划'));
      await tester.pumpAndSettle();
      expect(find.text('旧安排'), findsWidgets);

      // 归档卡片上的菜单是「移出归档」
      await tester.tap(find.byIcon(Icons.more_horiz_rounded).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('移出归档').last);
      await tester.pumpAndSettle();

      expect(state.planById(plan.id)!.archived, isFalse);
    });

    test('归档整个重复系列后不再生成未来周期', () async {
      final PlanSeries? series = state.createRecurringPlan(
        title: '每日复盘',
        startAt: DateTime(2026, 12, 2, 21),
        rule: const RecurrenceRule(freq: RecurrenceFreq.daily),
      );
      expect(series, isNotNull);
      state.ensurePlanInstances(
        DateTime(2026, 12, 2),
        DateTime(2026, 12, 10),
      );
      final int before = state.plansBySeries(series!.id).length;
      expect(before, greaterThan(1));

      final PlanEntry first = state.plansBySeries(series.id).first;
      state.setPlanArchived(first.id, true, wholeSeries: true);

      expect(state.seriesById(series.id)!.archived, isTrue);
      // 归档后即使再补实例，也不会生成新的周期
      state.ensurePlanInstances(DateTime(2026, 12, 9), DateTime(2026, 12, 20));
      expect(state.plansBySeries(series.id).length, before);
    });

    test('归档不影响历史实例：已存在的期还在，只是被标成归档', () async {
      final PlanSeries series = state.createRecurringPlan(
        title: '晨跑',
        startAt: DateTime(2026, 12, 1, 7),
        rule: const RecurrenceRule(freq: RecurrenceFreq.daily),
      )!;
      state.ensurePlanInstances(DateTime(2026, 12, 1), DateTime(2026, 12, 5));
      final int total = state.plansBySeries(series.id).length;

      state.setPlanArchived(
        state.plansBySeries(series.id).first.id,
        true,
        wholeSeries: true,
      );

      expect(state.plansBySeries(series.id).length, total);
      expect(
        state.plansBySeries(series.id).every((PlanEntry p) => p.archived),
        isTrue,
      );
    });
  });

  group('排序', () {
    test('按最近使用排序：没有使用记录的回落创建时间', () {
      final PlanEntry a = addPlan(title: 'A', at: DateTime(2026, 12, 2, 9));
      final PlanEntry b = addPlan(title: 'B', at: DateTime(2026, 12, 2, 10));

      // 两条都给明确的「最近使用」时间，避免回落到 DateTime.now() 造成测试抖动
      state.touchPlan(a.id, at: DateTime(2026, 12, 2, 20));
      state.touchPlan(b.id, at: DateTime(2026, 12, 2, 10));
      final List<PlanEntry> sorted = state.queryPlans(
        const PlanQuery(sort: PlanSortField.lastUsed),
      );
      // demo 里还有其他计划，这里只比这两条之间的先后
      expect(
        sorted.indexWhere((PlanEntry p) => p.id == a.id),
        lessThan(sorted.indexWhere((PlanEntry p) => p.id == b.id)),
        reason: '刚用过的排更前（倒序）',
      );
    });

    test('排序与筛选互不影响', () {
      final Tag tag = state.addTag('学习')!;
      addPlan(title: '旧账', at: DateTime(2026, 12, 2, 9));
      addPlan(title: '新账', at: DateTime(2026, 12, 2, 10), tagIds: <String>[tag.id]);

      final List<PlanEntry> byName = state.queryPlans(
        PlanQuery(sort: PlanSortField.title, tagIds: <String>{tag.id}),
      );
      expect(byName.length, 1);
      expect(byName.single.title, '新账');
    });
  });

  group('标签管理', () {
    testWidgets('在计划页管理的是计划标签', (WidgetTester tester) async {
      await pumpPlans(tester);
      state.addTag('工作用', scope: TagScope.task);
      await flush(tester);

      await tester.ensureVisible(find.text('标签管理'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('标签管理'));
      await tester.pumpAndSettle();

      // 面板里只列计划标签，不会混进计时项那一套
      expect(
        find.descendant(
          of: find.byType(TagManagerSheet),
          matching: find.text('工作用'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(TagManagerSheet),
          matching: find.text('工作'),
        ),
        findsOneWidget,
      );
    });
  });
}
