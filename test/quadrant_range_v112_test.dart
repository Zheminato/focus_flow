import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_plan_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/features/quadrants/application/quadrant_plans.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:focus_flow/shared/models/quadrant_range.dart';
import 'package:focus_flow/shared/utils/date_labels.dart';

/// V1.1.2：四象限的日 / 周 / 月范围与已完成置尾。
///
/// 这组用例锁住的是**口径**，不是像素：
/// 1. 12 月 8 日不该看到 12 月 5 日做完的事（V1.1.1 的普通计划「不看日期」
///    就是这条 bug 的成因）；
/// 2. 周 = 周一到周日，月 = 自然月，边界一条都不能漏；
/// 3. 已完成排在格子末尾，位置不能靠「碰巧按时间排」；
/// 4. 同一个重复系列在一个范围里只出现一条，否则「每天」的系列会刷满月视图。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 固定「今天」为 2026-12-08（星期二），让用例不受运行时间影响
  final DateTime today = DateTime(2026, 12, 8);

  PlanEntry makePlan(
    String id,
    String title, {
    required DateTime at,
    Quadrant quadrant = Quadrant.importantNotUrgent,
    bool isDone = false,
    bool scheduled = true,
    String? seriesId,
  }) {
    return PlanEntry(
      id: id,
      title: title,
      at: at,
      quadrant: quadrant,
      isDone: isDone,
      scheduled: scheduled,
      seriesId: seriesId,
      createdAt: at.subtract(const Duration(hours: 1)),
    );
  }

  List<String> titlesOf(Iterable<PlanEntry> plans) =>
      plans.map((PlanEntry plan) => plan.title).toList();

  List<PlanEntry> visible(
    Iterable<PlanEntry> plans, {
    Quadrant quadrant = Quadrant.importantNotUrgent,
    QuadrantRange range = QuadrantRange.day,
  }) {
    return QuadrantPlans.forQuadrant(
      plans,
      quadrant: quadrant,
      today: today,
      range: range,
    );
  }

  group('范围边界', () {
    test('2026-12-08 是星期二，本周从 12 月 7 日（周一）开始', () {
      expect(today.weekday, DateTime.tuesday);
      expect(DateLabels.weekStart(today), DateTime(2026, 12, 7));
      expect(QuadrantRange.week.startOf(today), DateTime(2026, 12, 7));
      expect(QuadrantRange.week.endOf(today), DateTime(2026, 12, 14));
    });

    test('日范围是当天 0 点到次日 0 点，左闭右开', () {
      expect(QuadrantRange.day.startOf(today), DateTime(2026, 12, 8));
      expect(QuadrantRange.day.endOf(today), DateTime(2026, 12, 9));

      expect(QuadrantRange.day.contains(DateTime(2026, 12, 8), today), isTrue);
      expect(
        QuadrantRange.day.contains(DateTime(2026, 12, 8, 23, 59), today),
        isTrue,
      );
      expect(QuadrantRange.day.contains(DateTime(2026, 12, 9), today), isFalse);
      expect(
        QuadrantRange.day.contains(DateTime(2026, 12, 7, 23, 59), today),
        isFalse,
      );
    });

    test('月范围是自然月，不跨到上月末或下月初', () {
      expect(QuadrantRange.month.startOf(today), DateTime(2026, 12, 1));
      expect(QuadrantRange.month.endOf(today), DateTime(2027, 1, 1));

      expect(QuadrantRange.month.contains(DateTime(2026, 12, 1), today), isTrue);
      expect(
        QuadrantRange.month.contains(DateTime(2026, 12, 31, 23, 59), today),
        isTrue,
      );
      expect(
        QuadrantRange.month.contains(DateTime(2026, 11, 30, 23, 59), today),
        isFalse,
      );
      expect(QuadrantRange.month.contains(DateTime(2027, 1, 1), today), isFalse);
    });

    test('二月边界：闰年 2 月 29 日属于当月', () {
      final DateTime feb = DateTime(2028, 2, 15);
      expect(QuadrantRange.month.endOf(feb), DateTime(2028, 3, 1));
      expect(QuadrantRange.month.contains(DateTime(2028, 2, 29), feb), isTrue);
    });
  });

  group('日视图：12 月 8 日只看 12 月 8 日', () {
    test('12 月 5 日做完的事不会出现在 12 月 8 日的格子里（本次要修的 bug）', () {
      final List<PlanEntry> plans = <PlanEntry>[
        makePlan('a', '五天前做完的', at: DateTime(2026, 12, 5, 10), isDone: true),
        makePlan('b', '今天的', at: DateTime(2026, 12, 8, 9)),
      ];

      expect(titlesOf(visible(plans)), <String>['今天的']);
    });

    test('过去未完成的事同样不出现，只看当天', () {
      final List<PlanEntry> plans = <PlanEntry>[
        makePlan('a', '昨天没做完的', at: DateTime(2026, 12, 7, 10)),
        makePlan('b', '今天的', at: DateTime(2026, 12, 8, 9)),
      ];

      expect(titlesOf(visible(plans)), <String>['今天的']);
    });

    test('当天已完成的事仍显示，但排在未完成之后', () {
      final List<PlanEntry> plans = <PlanEntry>[
        makePlan('a', '上午做完的', at: DateTime(2026, 12, 8, 8), isDone: true),
        makePlan('b', '下午要做的', at: DateTime(2026, 12, 8, 14)),
        makePlan('c', '傍晚要做的', at: DateTime(2026, 12, 8, 18)),
      ];

      expect(
        titlesOf(visible(plans)),
        <String>['下午要做的', '傍晚要做的', '上午做完的'],
      );
    });

    test('已完成内部也按时间升序，早做完的排更前', () {
      final List<PlanEntry> plans = <PlanEntry>[
        makePlan('a', '中午做完', at: DateTime(2026, 12, 8, 12), isDone: true),
        makePlan('b', '早上做完', at: DateTime(2026, 12, 8, 7), isDone: true),
      ];

      expect(titlesOf(visible(plans)), <String>['早上做完', '中午做完']);
    });
  });

  group('周视图：本周一到本周日', () {
    test('包含本周一 0 点到周日 23:59，不含上周日与下周一', () {
      final List<PlanEntry> plans = <PlanEntry>[
        makePlan('sun_prev', '上周日', at: DateTime(2026, 12, 6, 23, 59)),
        makePlan('mon', '本周一', at: DateTime(2026, 12, 7)),
        makePlan('tue', '本周二', at: DateTime(2026, 12, 8, 9)),
        makePlan('sun', '本周日', at: DateTime(2026, 12, 13, 23, 59)),
        makePlan('mon_next', '下周一', at: DateTime(2026, 12, 14)),
      ];

      expect(
        titlesOf(visible(plans, range: QuadrantRange.week)),
        <String>['本周一', '本周二', '本周日'],
      );
    });

    test('跨月的周照样按周算：12 月 1 日那周包含 11 月 30 日', () {
      final DateTime dec1 = DateTime(2026, 12, 1);
      expect(DateLabels.weekStart(dec1), DateTime(2026, 11, 30));

      final List<PlanEntry> plans = <PlanEntry>[
        makePlan('a', '11月30日', at: DateTime(2026, 11, 30, 8)),
        makePlan('b', '12月1日', at: DateTime(2026, 12, 1, 8)),
      ];

      final List<PlanEntry> shown = QuadrantPlans.forQuadrant(
        plans,
        quadrant: Quadrant.importantNotUrgent,
        today: dec1,
        range: QuadrantRange.week,
      );
      expect(titlesOf(shown), <String>['11月30日', '12月1日']);
    });

    test('周视图里已完成依然沉底', () {
      final List<PlanEntry> plans = <PlanEntry>[
        makePlan('a', '周一做完', at: DateTime(2026, 12, 7, 9), isDone: true),
        makePlan('b', '周三要做', at: DateTime(2026, 12, 9, 9)),
      ];

      expect(
        titlesOf(visible(plans, range: QuadrantRange.week)),
        <String>['周三要做', '周一做完'],
      );
    });
  });

  group('月视图：自然月', () {
    test('包含 12 月 1 日与 12 月 31 日，不含 11 月 30 日与次年 1 月 1 日', () {
      final List<PlanEntry> plans = <PlanEntry>[
        makePlan('prev', '11月30日', at: DateTime(2026, 11, 30, 23, 59)),
        makePlan('first', '12月1日', at: DateTime(2026, 12, 1)),
        makePlan('last', '12月31日', at: DateTime(2026, 12, 31, 23, 59)),
        makePlan('next', '1月1日', at: DateTime(2027, 1, 1)),
      ];

      expect(
        titlesOf(visible(plans, range: QuadrantRange.month)),
        <String>['12月1日', '12月31日'],
      );
    });

    test('用户场景：12 月 5 日做完的事在月视图里沉底', () {
      final List<PlanEntry> plans = <PlanEntry>[
        makePlan('done', '12月5日做完的', at: DateTime(2026, 12, 5, 10), isDone: true),
        makePlan('todo', '12月9日要做的', at: DateTime(2026, 12, 9, 10)),
        makePlan('todo2', '12月2日要做的', at: DateTime(2026, 12, 2, 10)),
      ];

      expect(
        titlesOf(visible(plans, range: QuadrantRange.month)),
        <String>['12月2日要做的', '12月9日要做的', '12月5日做完的'],
      );
    });
  });

  group('重复系列去重', () {
    test('每天重复的系列在月视图只留一条，取最早的未完成', () {
      final List<PlanEntry> plans = <PlanEntry>[
        for (int day = 1; day <= 31; day++)
          makePlan(
            'daily_$day',
            '每天背单词 $day',
            at: DateTime(2026, 12, day, 8),
            seriesId: 'daily',
            isDone: day <= 5,
          ),
      ];

      final List<PlanEntry> shown = visible(
        plans,
        range: QuadrantRange.month,
      );
      expect(shown, hasLength(1), reason: '31 期只能留 1 条');
      expect(shown.single.title, '每天背单词 6');
    });

    test('系列在范围内全部完成时，留最早一期（放在已完成里）', () {
      final List<PlanEntry> plans = <PlanEntry>[
        makePlan(
          's_1',
          '周一那期',
          at: DateTime(2026, 12, 7, 9),
          seriesId: 's',
          isDone: true,
        ),
        makePlan(
          's_2',
          '周二那期',
          at: DateTime(2026, 12, 8, 9),
          seriesId: 's',
          isDone: true,
        ),
      ];

      final List<PlanEntry> shown = visible(plans, range: QuadrantRange.week);
      expect(titlesOf(shown), <String>['周一那期']);
    });

    test('不同系列各留一条，互不影响', () {
      final List<PlanEntry> plans = <PlanEntry>[
        makePlan('a1', '系列A周一', at: DateTime(2026, 12, 7, 8), seriesId: 'A'),
        makePlan('a2', '系列A周二', at: DateTime(2026, 12, 8, 8), seriesId: 'A'),
        makePlan('b1', '系列B周三', at: DateTime(2026, 12, 9, 8), seriesId: 'B'),
      ];

      expect(
        titlesOf(visible(plans, range: QuadrantRange.week)),
        <String>['系列A周一', '系列B周三'],
      );
    });

    test('昨天那一期与今天那一期在日视图里只算今天这条', () {
      final List<PlanEntry> plans = <PlanEntry>[
        makePlan(
          'y',
          '昨天那期',
          at: DateTime(2026, 12, 7, 8),
          seriesId: 's',
        ),
        makePlan('t', '今天那期', at: DateTime(2026, 12, 8, 8), seriesId: 's'),
      ];

      expect(titlesOf(visible(plans)), <String>['今天那期']);
    });
  });

  group('未安排任务', () {
    test('未安排任务在所有范围里都保留', () {
      final PlanEntry unscheduled = makePlan(
        'u',
        '还没排期的事',
        at: DateTime(2026, 12, 1, 10),
        scheduled: false,
      );

      for (final QuadrantRange range in QuadrantRange.values) {
        expect(
          titlesOf(visible(<PlanEntry>[unscheduled], range: range)),
          <String>['还没排期的事'],
          reason: '$range 视图应保留未安排任务',
        );
      }
    });

    test('未安排任务的占位时刻不参与范围判断', () {
      // at 落在两个月前，但因为它未安排，月视图里仍然在
      final PlanEntry old = makePlan(
        'u',
        '很早建但没排期',
        at: DateTime(2026, 10, 1, 10),
        scheduled: false,
      );
      expect(
        titlesOf(visible(<PlanEntry>[old], range: QuadrantRange.month)),
        <String>['很早建但没排期'],
      );
    });
  });

  group('象限隔离与计数', () {
    test('范围过滤不会把计划挪到别的象限', () {
      final List<PlanEntry> plans = <PlanEntry>[
        makePlan(
          'a',
          '紧急的事',
          at: DateTime(2026, 12, 8, 9),
          quadrant: Quadrant.urgentImportant,
        ),
        makePlan(
          'b',
          '不紧急的事',
          at: DateTime(2026, 12, 8, 10),
          quadrant: Quadrant.notUrgentNotImportant,
        ),
      ];

      expect(
        titlesOf(visible(plans, quadrant: Quadrant.urgentImportant)),
        <String>['紧急的事'],
      );
      expect(
        titlesOf(visible(plans, quadrant: Quadrant.notUrgentNotImportant)),
        <String>['不紧急的事'],
      );
      expect(visible(plans, quadrant: Quadrant.urgentNotImportant), isEmpty);
    });

    test('未归类的计划在任何范围都不出现', () {
      final PlanEntry none = PlanEntry(
        id: 'n',
        title: '没归类',
        at: DateTime(2026, 12, 8, 9),
        createdAt: DateTime(2026, 12, 8, 8),
      );

      for (final QuadrantRange range in QuadrantRange.values) {
        for (final Quadrant quadrant in Quadrant.values) {
          expect(visible(<PlanEntry>[none], quadrant: quadrant, range: range),
              isEmpty);
        }
      }
    });

    test('countVisible 与四个象限实际条数一致', () {
      final List<PlanEntry> plans = <PlanEntry>[
        makePlan('a', '今天A', at: DateTime(2026, 12, 8, 9)),
        makePlan(
          'b',
          '今天B',
          at: DateTime(2026, 12, 8, 10),
          quadrant: Quadrant.urgentImportant,
        ),
        makePlan(
          'c',
          '上周C',
          at: DateTime(2026, 12, 3, 10),
          quadrant: Quadrant.urgentImportant,
        ),
      ];

      for (final QuadrantRange range in QuadrantRange.values) {
        final int counted = QuadrantPlans.countVisible(
          plans,
          today: today,
          range: range,
        );
        final int actual = Quadrant.values.fold<int>(
          0,
          (int sum, Quadrant quadrant) =>
              sum + visible(plans, quadrant: quadrant, range: range).length,
        );
        expect(counted, actual, reason: '$range 的计数口径应与列表一致');
      }
    });
  });

  group('接进 AppState 之后', () {
    AppState buildState(List<PlanEntry> plans) {
      return AppState.withRepositories(
        taskRepository: InMemoryTaskRepository(),
        noteRepository: InMemoryNoteRepository(),
        planRepository: InMemoryPlanRepository(plans),
        now: DateTime(2026, 12, 8, 9),
      );
    }

    test('默认按日视图取数，上周五做完的事不再出现', () {
      final AppState state = buildState(<PlanEntry>[
        makePlan('old', '上周五做完的', at: DateTime(2026, 12, 4, 10), isDone: true),
        makePlan('now', '今天的', at: DateTime(2026, 12, 8, 10)),
      ]);
      addTearDown(state.dispose);

      expect(
        titlesOf(state.plansInQuadrant(Quadrant.importantNotUrgent)),
        <String>['今天的'],
      );
    });

    test('切到月视图能看到同一条，且仍在末尾', () {
      final AppState state = buildState(<PlanEntry>[
        makePlan('old', '上周五做完的', at: DateTime(2026, 12, 4, 10), isDone: true),
        makePlan('now', '今天的', at: DateTime(2026, 12, 8, 10)),
      ]);
      addTearDown(state.dispose);

      expect(
        titlesOf(
          state.plansInQuadrant(
            Quadrant.importantNotUrgent,
            range: QuadrantRange.month,
          ),
        ),
        <String>['今天的', '上周五做完的'],
      );
    });

    test('完成状态变化后，位置立刻从待办区移到已完成区', () {
      final AppState state = buildState(<PlanEntry>[
        makePlan('a', '上午的事', at: DateTime(2026, 12, 8, 8)),
        makePlan('b', '下午的事', at: DateTime(2026, 12, 8, 15)),
      ]);
      addTearDown(state.dispose);

      expect(
        titlesOf(state.plansInQuadrant(Quadrant.importantNotUrgent)),
        <String>['上午的事', '下午的事'],
      );

      expect(state.togglePlan('a'), isTrue);
      expect(
        titlesOf(state.plansInQuadrant(Quadrant.importantNotUrgent)),
        <String>['下午的事', '上午的事'],
        reason: '勾掉的应该立刻沉到末尾',
      );
    });
  });

  // SharedPreferences 在部分路径上会被间接读取，这里统一初始化一次，
  // 避免个别用例因为平台通道未就绪而依赖执行顺序。
  setUpAll(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });
}
