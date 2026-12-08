import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/repositories/in_memory_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_plan_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/features/quadrants/application/quadrant_plans.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/focus_session.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:focus_flow/shared/models/quadrant_range.dart';

/// V1.1.1 Bug 2：重复计划在四象限里只显示「今天」的那一期。
///
/// 这一组用例全部围绕**日期口径**：重复计划的过去与未来实例必须留在库里
/// （日历、提醒、历史都要用），只是不进四象限。
void main() {
  /// 固定「今天」为本地日期，避免用例随运行时间漂移
  final DateTime today = DateTime(2026, 12, 2);
  final DateTime yesterday = DateUtils.dateOnly(today).subtract(
    const Duration(days: 1),
  );
  final DateTime tomorrow = DateUtils.dateOnly(today).add(
    const Duration(days: 1),
  );

  DateTime at(DateTime day, int hour) =>
      DateTime(day.year, day.month, day.day, hour);

  /// 造一期重复计划的实例
  PlanEntry occurrence(
    String series,
    DateTime start, {
    Quadrant? quadrant = Quadrant.importantNotUrgent,
    bool isDone = false,
    bool isException = false,
  }) {
    final String key =
        '${start.year.toString().padLeft(4, '0')}-'
        '${start.month.toString().padLeft(2, '0')}-'
        '${start.day.toString().padLeft(2, '0')}';
    return PlanEntry(
      id: 'plan_${series}_$key',
      title: '系列 $series',
      at: start,
      quadrant: quadrant,
      isDone: isDone,
      isException: isException,
      seriesId: series,
      occurrenceKey: key,
      createdAt: DateTime(2026, 11, 1, 8),
    );
  }

  /// 普通（非重复）计划
  PlanEntry plain(
    String id,
    String title,
    DateTime start, {
    Quadrant? quadrant = Quadrant.importantNotUrgent,
    bool isDone = false,
  }) {
    return PlanEntry(
      id: id,
      title: title,
      at: start,
      quadrant: quadrant,
      isDone: isDone,
      createdAt: DateTime(2026, 11, 1, 8),
    );
  }

  AppState buildState(List<PlanEntry> plans, {List<FocusSession> sessions = const <FocusSession>[]}) {
    return AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      planRepository: InMemoryPlanRepository(plans),
      sessionRepository: InMemoryFocusSessionRepository(sessions),
      now: DateTime(2026, 12, 2, 9),
    );
  }

  List<String> titlesIn(List<PlanEntry> plans) =>
      plans.map((PlanEntry plan) => plan.title).toList();

  group('每日 / 每周 / 每月 / 自定义只显示今天', () {
    test('每天重复：只有今天的实例进四象限，昨天与明天都不进', () {
      final PlanEntry old = occurrence('daily', at(yesterday, 8));
      final PlanEntry todayItem = occurrence('daily', at(today, 8));
      final PlanEntry next = occurrence('daily', at(tomorrow, 8));
      final PlanEntry future = occurrence(
        'daily',
        at(today.add(const Duration(days: 35)), 8),
      );

      final List<PlanEntry> visible = QuadrantPlans.forQuadrant(
        <PlanEntry>[old, todayItem, next, future],
        quadrant: Quadrant.importantNotUrgent,
        today: today,
      );

      expect(visible.map((PlanEntry p) => p.id), <String>[todayItem.id]);
    });

    test('每周 / 每月 / 每自定义：各自只留今天那一期', () {
      final PlanEntry weeklyToday = occurrence('weekly', at(today, 9));
      final PlanEntry weeklyOld = occurrence(
        'weekly',
        at(today.subtract(const Duration(days: 7)), 9),
      );
      final PlanEntry monthlyToday = occurrence('monthly', at(today, 10));
      final PlanEntry monthlyNext = occurrence('monthly', at(today.add(const Duration(days: 31)), 10));
      final PlanEntry customToday = occurrence('custom', at(today, 11));
      final PlanEntry customOld = occurrence(
        'custom',
        at(today.subtract(const Duration(days: 3)), 11),
      );

      final List<PlanEntry> visible = QuadrantPlans.forQuadrant(
        <PlanEntry>[
          weeklyOld,
          weeklyToday,
          monthlyNext,
          monthlyToday,
          customOld,
          customToday,
        ],
        quadrant: Quadrant.importantNotUrgent,
        today: today,
      );

      expect(
        visible.map((PlanEntry p) => p.seriesId),
        <String>['weekly', 'monthly', 'custom'],
        reason: '三个系列各留今天一条，顺序按时间',
      );
      expect(visible.map((PlanEntry p) => p.id), <String>[
        weeklyToday.id,
        monthlyToday.id,
        customToday.id,
      ]);
    });

    test('今天不是重复日期时不显示（整条系列在这一天沉默）', () {
      // 每周一三五的系列：今天（周三）有；换成周二就该一条都不显示
      final PlanEntry wed = occurrence('mwf', at(today, 8));
      final PlanEntry fri = occurrence('mwf', at(today.add(const Duration(days: 2)), 8));

      final DateTime tuesday = today.subtract(const Duration(days: 1));
      expect(
        QuadrantPlans.forQuadrant(
          <PlanEntry>[wed, fri],
          quadrant: Quadrant.importantNotUrgent,
          today: tuesday,
        ),
        isEmpty,
      );
      expect(
        QuadrantPlans.forQuadrant(
          <PlanEntry>[wed, fri],
          quadrant: Quadrant.importantNotUrgent,
          today: today,
        ),
        hasLength(1),
      );
    });

    test('被跳过的周期不显示：库里没有那一行，四象限也不会凭空补出来', () {
      final AppState state = buildState(<PlanEntry>[
        occurrence('skip', at(yesterday, 8)),
        // 今天的这一期被用户删除（skipOccurrence 已把行删掉）
        occurrence('skip', at(tomorrow, 8)),
      ]);
      addTearDown(state.dispose);

      expect(state.plansInQuadrant(Quadrant.importantNotUrgent), isEmpty);
      // 历史与未来实例仍然在库里
      expect(state.plansBySeries('skip'), hasLength(2));
    });
  });

  group('单次修改过的周期', () {
    test('今天那期被挪到明天后，今天不显示，明天显示', () {
      final PlanEntry moved = occurrence(
        'moved',
        at(tomorrow, 8),
        isException: true,
      );

      expect(
        QuadrantPlans.forQuadrant(
          <PlanEntry>[moved],
          quadrant: Quadrant.importantNotUrgent,
          today: today,
        ),
        isEmpty,
      );
      expect(
        QuadrantPlans.forQuadrant(
          <PlanEntry>[moved],
          quadrant: Quadrant.importantNotUrgent,
          today: tomorrow,
        ).map((PlanEntry p) => p.id),
        <String>[moved.id],
      );
    });

    test('本来明天的期被挪到今天后，今天正常显示', () {
      final PlanEntry pulledIn = occurrence(
        'pulled',
        at(today, 20),
        isException: true,
      );
      expect(
        QuadrantPlans.forQuadrant(
          <PlanEntry>[pulledIn],
          quadrant: Quadrant.importantNotUrgent,
          today: today,
        ).map((PlanEntry p) => p.id),
        <String>[pulledIn.id],
      );
    });

    test('改一期不影响同系列其他期：昨天与明天仍然被日期挡在外面', () {
      final PlanEntry old = occurrence('mix', at(yesterday, 8));
      final PlanEntry todayOne = occurrence('mix', at(today, 8), isException: true);
      final PlanEntry next = occurrence('mix', at(tomorrow, 8));

      final List<PlanEntry> visible = QuadrantPlans.forQuadrant(
        <PlanEntry>[old, todayOne, next],
        quadrant: Quadrant.importantNotUrgent,
        today: today,
      );
      expect(visible.map((PlanEntry p) => p.id), <String>[todayOne.id]);
    });
  });

  group('完成状态与去重', () {
    test('今天已完成的实例照常显示，完成状态不被重置', () {
      final PlanEntry doneToday = occurrence(
        'done',
        at(today, 8),
        isDone: true,
      );
      final AppState state = buildState(<PlanEntry>[doneToday]);
      addTearDown(state.dispose);

      final List<PlanEntry> visible = state.plansInQuadrant(
        Quadrant.importantNotUrgent,
      );
      expect(visible, hasLength(1));
      expect(visible.single.isDone, isTrue);
      expect(state.planById(doneToday.id)!.isDone, isTrue);
    });

    test('同一系列今天有两条异常记录时只显示一条', () {
      final PlanEntry first = occurrence('dup', at(today, 8));
      final PlanEntry second = occurrence('dup', at(today, 9))..id;
      final PlanEntry duplicate = PlanEntry(
        id: 'plan_dup_copy',
        title: first.title,
        at: at(today, 9),
        quadrant: Quadrant.importantNotUrgent,
        seriesId: 'dup',
        occurrenceKey: '2026-12-02-copy',
        createdAt: DateTime(2026, 11, 1, 8),
      );

      expect(second.id, isNot(duplicate.id));
      final List<PlanEntry> visible = QuadrantPlans.forQuadrant(
        <PlanEntry>[first, duplicate],
        quadrant: Quadrant.importantNotUrgent,
        today: today,
      );
      expect(visible, hasLength(1));
    });

    test('重复进入页面不会多出实例', () {
      final AppState state = buildState(<PlanEntry>[
        occurrence('daily', at(today, 8)),
      ]);
      addTearDown(state.dispose);

      final int before = state.planById('plan_daily_2026-12-02') == null ? 0 : 1;
      for (int i = 0; i < 3; i++) {
        state.plansInQuadrant(Quadrant.importantNotUrgent);
      }
      // 展示层只读，不生成任何东西
      expect(state.plansBySeries('daily'), hasLength(before));
      expect(state.plansInQuadrant(Quadrant.importantNotUrgent), hasLength(1));
    });
  });

  group('普通计划同样受范围约束', () {
    test('日视图只看今天，周视图含本周其余日，月视图含本月', () {
      final AppState state = buildState(<PlanEntry>[
        plain('n1', '今天的事', at(today, 10)),
        plain('n2', '明天的事', at(tomorrow, 10)),
        plain('n3', '下周的事', at(today.add(const Duration(days: 7)), 10)),
        plain('n4', '已经做完的事', at(today, 11), isDone: true),
      ]);
      addTearDown(state.dispose);

      // V1.1.2 起普通计划不再「不看日期」：默认日视图只剩当天两条，
      // 已完成的沉到末尾。
      expect(
        titlesIn(state.plansInQuadrant(Quadrant.importantNotUrgent)),
        <String>['今天的事', '已经做完的事'],
      );

      // 本周（12 月 1 日那周的周一 ~ 周日）含明天，不含下周同一时刻
      expect(
        titlesIn(
          state.plansInQuadrant(
            Quadrant.importantNotUrgent,
            range: QuadrantRange.week,
          ),
        ),
        <String>['今天的事', '明天的事', '已经做完的事'],
      );

      // 本月 12 月：今天、明天、下周都在范围内
      expect(
        titlesIn(
          state.plansInQuadrant(
            Quadrant.importantNotUrgent,
            range: QuadrantRange.month,
          ),
        ),
        <String>['今天的事', '明天的事', '下周的事', '已经做完的事'],
      );
    });

    test('未归类的普通计划永远不会出现在任何象限', () {
      final AppState state = buildState(<PlanEntry>[
        plain('n5', '没归类的事', at(today, 10), quadrant: null),
        plain('n6', '归了类的事', at(today, 11)),
      ]);
      addTearDown(state.dispose);

      expect(
        titlesIn(state.plansInQuadrant(Quadrant.importantNotUrgent)),
        <String>['归了类的事'],
      );
    });

    test('重复计划与普通计划混在一起时互不影响', () {
      final AppState state = buildState(<PlanEntry>[
        plain('n7', '普通今天', at(today, 9)),
        occurrence('s1', at(today, 12)),
        occurrence('s1', at(tomorrow, 12)),
        occurrence('s1', at(yesterday, 12)),
      ]);
      addTearDown(state.dispose);

      expect(
        titlesIn(state.plansInQuadrant(Quadrant.importantNotUrgent)),
        <String>['普通今天', '系列 s1'],
      );
    });
  });

  group('不过度影响其他模块', () {
    test('日历仍然能看到过去与未来的全部实例', () {
      final AppState state = buildState(<PlanEntry>[
        occurrence('daily', at(yesterday, 8)),
        occurrence('daily', at(today, 8)),
        occurrence('daily', at(tomorrow, 8)),
      ]);
      addTearDown(state.dispose);

      // 四象限只留今天
      expect(state.plansInQuadrant(Quadrant.importantNotUrgent), hasLength(1));
      // 日历区间查询原样返回三期
      expect(
        state.plansBetween(yesterday, tomorrow),
        hasLength(3),
        reason: '四象限的过滤不能影响日历',
      );
      expect(state.plansOn(yesterday), hasLength(1));
      expect(state.plansOn(tomorrow), hasLength(1));
      expect(state.hasPlansOn(tomorrow), isTrue);
    });

    test('提醒排程的取数不受影响：库里的实例一条没少', () {
      final List<PlanEntry> rows = <PlanEntry>[
        occurrence('daily', at(yesterday, 8)),
        occurrence('daily', at(today, 8)),
        occurrence('daily', at(tomorrow, 8)),
        occurrence('daily', at(today.add(const Duration(days: 30)), 8)),
      ];
      final AppState state = buildState(rows);
      addTearDown(state.dispose);

      state.plansInQuadrant(Quadrant.importantNotUrgent);
      // 提醒排程读的是仓储全量，过滤只发生在四象限这一条查询上
      expect(state.plansBySeries('daily'), hasLength(4));
    });

    test('历史计时与统计不受四象限过滤影响', () {
      final FocusSession session = FocusSession(
        id: 'fs1',
        taskTitleSnapshot: '高数',
        mode: TimerMode.countdown,
        startedAt: DateTime(2026, 12, 2, 8),
        endedAt: DateTime(2026, 12, 2, 8, 25),
        actualFocusSeconds: 25 * 60,
        targetSeconds: 25 * 60,
        completionReason: FocusEndReason.targetReached,
        createdAt: DateTime(2026, 12, 2, 8, 25),
      );
      final AppState state = buildState(
        <PlanEntry>[
          occurrence('daily', at(yesterday, 8)),
          occurrence('daily', at(today, 8)),
          occurrence('daily', at(tomorrow, 8)),
        ],
        sessions: <FocusSession>[session],
      );
      addTearDown(state.dispose);

      state.plansInQuadrant(Quadrant.importantNotUrgent);
      expect(state.todayFocusMinutes, 25);
      expect(state.planCount, 3, reason: '统计口径仍是全部已安排计划');
    });

    test('四象限计数与格子里看到的条数一致', () {
      final List<PlanEntry> rows = <PlanEntry>[
        plain('n1', '普通', at(today, 9)),
        occurrence('s1', at(today, 10)),
        occurrence('s1', at(tomorrow, 10)),
        occurrence('s2', at(today.add(const Duration(days: 3)), 10), quadrant: Quadrant.urgentImportant),
      ];
      expect(
        QuadrantPlans.countVisible(rows, today: today),
        2,
        reason: '普通 1 条 + 今天一期的 s1；s2 今天没有期，不算',
      );
    });
  });

  group('本地日期边界', () {
    test('今天 00:05 的实例算今天，昨天 23:55 与明天 00:05 都不算', () {
      final PlanEntry earlyToday = occurrence(
        'boundary',
        DateTime(today.year, today.month, today.day, 0, 5),
      );
      final PlanEntry lateYesterday = occurrence(
        'boundary2',
        DateTime(yesterday.year, yesterday.month, yesterday.day, 23, 55),
      );
      final PlanEntry justTomorrow = occurrence(
        'boundary3',
        DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 0, 5),
      );

      final List<PlanEntry> visible = QuadrantPlans.forQuadrant(
        <PlanEntry>[lateYesterday, earlyToday, justTomorrow],
        quadrant: Quadrant.importantNotUrgent,
        today: DateTime(today.year, today.month, today.day, 23, 59),
      );
      expect(visible.map((PlanEntry p) => p.id), <String>[earlyToday.id]);
    });

    test('today 传进来的时分不影响判断（只看年月日）', () {
      final PlanEntry item = occurrence('daily', at(today, 8));
      for (final int hour in <int>[0, 8, 12, 23]) {
        expect(
          QuadrantPlans.forQuadrant(
            <PlanEntry>[item],
            quadrant: Quadrant.importantNotUrgent,
            today: DateTime(today.year, today.month, today.day, hour, 30),
          ),
          hasLength(1),
        );
      }
    });
  });
}
