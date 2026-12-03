import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/plans/presentation/plans_calendar_page.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_month_view.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_week_view.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/recurrence_rule.dart';

import 'support/fake_clock.dart';

/// V1.1.0 日历：格子里看得见安排、未安排区能拖进日历、
/// 重复计划改期必须先问「仅本次 / 整个系列」。
void main() {
  late AppState state;
  late TimerController timer;

  final DateTime today = DateTime(2026, 12, 2);

  /// 打开计划页：窄屏走底部导航，宽屏（>=1024）走没有文字标签的侧边栏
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
    // 日历已经拆成全屏页：进计划页后点页头日历钮，
    // 下面这些用例都是在日历页里操作的。
    await tester.tap(find.byIcon(Icons.calendar_month_rounded).first);
    await tester.pumpAndSettle();
  }

  /// 只在全屏日历内部找，避免命中底层计划页的元素
  Finder inCalendar(Finder matching) =>
      find.descendant(of: find.byType(PlansCalendarPage), matching: matching);

  Future<void> showMonth(WidgetTester tester) async {
    await tester.tap(find.text('月'));
    await tester.pumpAndSettle();
  }

  Future<void> showWeek(WidgetTester tester) async {
    await tester.tap(find.text('周'));
    await tester.pumpAndSettle();
  }

  /// 直接改数据后要让界面跑完一轮：
  /// 提醒重排有 400ms 合并窗口，不推进时间的话测试结束时会留下待处理 Timer。
  Future<void> flush(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
  }

  group('月视图', () {
    testWidgets('宽屏格子里直接显示时间和标题，不再只有小圆点', (WidgetTester tester) async {
      await pumpPlans(tester);
      await showMonth(tester);

      // demo 数据里今天有「晨会：对齐本周排期」
      expect(
        find.descendant(
          of: inCalendar(find.byType(PlanMonthView)),
          matching: find.text('晨会：对齐本周排期'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('同一天超过两条时显示「还有 N 项」', (WidgetTester tester) async {
      await pumpPlans(tester);

      // 全屏格子比原来高，一屏能放下的条数也多了：
      // 补到 12 条，必然有几条放不下，收成「还有 N 项」
      for (int i = 0; i < 10; i++) {
        state.createPlan(title: '任务 $i', at: DateTime(2026, 12, 2, 13 + i));
      }
      await flush(tester);
      await showMonth(tester);

      expect(
        find.descendant(
          of: inCalendar(find.byType(PlanMonthView)),
          matching: find.textContaining('还有'),
        ),
        findsWidgets,
      );
    });
  });

  group('周视图', () {
    testWidgets('时间轴上按时间画出任务块', (WidgetTester tester) async {
      await pumpPlans(tester);
      await showWeek(tester);

      expect(inCalendar(find.byType(PlanWeekView)), findsOneWidget);
      expect(
        find.descendant(
          of: inCalendar(find.byType(PlanWeekView)),
          matching: find.text('晨会：对齐本周排期'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('全天任务进顶部全天区，不占时间轴', (WidgetTester tester) async {
      await pumpPlans(tester);
      await showWeek(tester);
      state.createPlan(title: '交材料', at: DateTime(2026, 12, 2), allDay: true);
      await flush(tester);

      final PlanEntry allDay = state
          .plansOn(today)
          .firstWhere((PlanEntry plan) => plan.title == '交材料');
      expect(allDay.allDay, isTrue);
      expect(
        find.descendant(
          of: inCalendar(find.byType(PlanWeekView)),
          matching: find.text('交材料'),
        ),
        findsOneWidget,
      );
    });
  });

  group('未安排任务', () {
    testWidgets('未安排的计划出现在未安排区，并带数量', (WidgetTester tester) async {
      await pumpPlans(tester);
      state.createUnscheduledPlan(title: '研究选题');
      await flush(tester);

      // 未安排的只出现在未安排区，不进日历
      expect(find.text('研究选题'), findsOneWidget);
      expect(
        state.plansOn(today).any((PlanEntry plan) => plan.title == '研究选题'),
        isFalse,
      );
      expect(state.unscheduledPlans.length, 1);
    });

    testWidgets('把未安排任务拖到某一天即完成安排', (WidgetTester tester) async {
      await pumpPlans(tester);
      state.createUnscheduledPlan(title: '研究选题');
      await flush(tester);
      await showMonth(tester);

      final Finder chip = find.text('研究选题');
      final Finder target = find.descendant(
        of: inCalendar(find.byType(PlanMonthView)),
        matching: find.text('9'),
      );

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(chip),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await gesture.moveTo(tester.getCenter(target));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      // 拖进日历不需要二次确认，直接落到 12 月 9 日
      expect(
        state
            .plansOn(DateTime(2026, 12, 9))
            .any((PlanEntry plan) => plan.title == '研究选题'),
        isTrue,
      );
    });
  });

  group('重复计划', () {
    // 12 月 5 日是周六；挑一个原本没有别的安排的日子，
    // 这样格子里的第一枚任务条就是它，拖拽目标明确。
    final DateTime recurringStart = DateTime(2026, 12, 5, 21);

    RecurrenceRule weeklySaturday() => const RecurrenceRule(
      freq: RecurrenceFreq.weekly,
      weekdays: <int>{DateTime.saturday},
    );

    testWidgets('拖动某一期必须先确认「仅本次 / 整个系列」', (WidgetTester tester) async {
      await pumpPlans(tester);

      state.createRecurringPlan(
        title: '每周复盘',
        startAt: recurringStart,
        rule: weeklySaturday(),
      );
      await tester.pumpAndSettle();
      await showMonth(tester);

      final Finder chip = find
          .descendant(
            of: inCalendar(find.byType(PlanMonthView)),
            matching: find.text('每周复盘'),
          )
          .first;
      final Finder target = find.descendant(
        of: inCalendar(find.byType(PlanMonthView)),
        matching: find.text('10'),
      );

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(chip),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await gesture.moveTo(tester.getCenter(target));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      // 确认框必须在改数据之前出现
      expect(find.text('这是重复计划'), findsOneWidget);
      expect(find.text('仅本次'), findsOneWidget);
      expect(find.text('整个系列'), findsOneWidget);

      await tester.tap(find.text('仅本次'));
      await tester.pumpAndSettle();

      expect(
        state
            .plansOn(DateTime(2026, 12, 10))
            .any((PlanEntry plan) => plan.title == '每周复盘'),
        isTrue,
        reason: '这一次被挪到 12 月 10 日',
      );
      expect(
        state
            .plansOn(DateTime(2026, 12, 5))
            .any((PlanEntry plan) => plan.title == '每周复盘'),
        isFalse,
        reason: '原日期不再保留这一期',
      );
    });

    testWidgets('取消确认框时数据一动不动', (WidgetTester tester) async {
      await pumpPlans(tester);

      state.createRecurringPlan(
        title: '每周复盘',
        startAt: recurringStart,
        rule: weeklySaturday(),
      );
      await tester.pumpAndSettle();
      await showMonth(tester);

      final int before = state.planCount;

      final Finder chip = find
          .descendant(
            of: inCalendar(find.byType(PlanMonthView)),
            matching: find.text('每周复盘'),
          )
          .first;
      final Finder target = find.descendant(
        of: inCalendar(find.byType(PlanMonthView)),
        matching: find.text('10'),
      );

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(chip),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await gesture.moveTo(tester.getCenter(target));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      expect(state.planCount, before);
      expect(
        state
            .plansOn(DateTime(2026, 12, 5))
            .any((PlanEntry plan) => plan.title == '每周复盘'),
        isTrue,
      );
    });
  });

  group('平板宽屏', () {
    testWidgets('宽屏下整月铺满，不溢出', (WidgetTester tester) async {
      await pumpPlans(tester, size: const Size(1400, 1000));
      await showMonth(tester);

      expect(tester.takeException(), isNull);
      expect(inCalendar(find.byType(PlanMonthView)), findsOneWidget);
      // 一天多条时直接显示标题，宽屏格子放得下
      expect(inCalendar(find.text('晨会：对齐本周排期')), findsOneWidget);
    });
  });
}
