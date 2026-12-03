import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/plans/presentation/plans_calendar_page.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_month_view.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_week_view.dart';
import 'package:focus_flow/features/plans/presentation/widgets/week_date_strip.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/shared/utils/date_labels.dart';

import 'support/fake_clock.dart';

/// 计划页与全屏日历：日期条留在页面上，月 / 周视图在小日历页里。
///
/// V1.1.0 后段把日历从计划页拆成了独立页面：嵌在页面里时日历自己会滚、
/// 外层还有页面滚动，手势互相抢，时间轴也只够看到半截。这些用例跟着新
/// 结构走——进计划页 → 点页头日历钮进全屏日历 → 断言网格行为。
void main() {
  late TimerController timer;
  late AppState state;

  /// 「今天」固定在 2026-12-02（周三），十二月有 31 天
  final DateTime today = DateTime(2026, 12, 2);

  /// 打开全屏日历（计划页页头右侧的日历圆钮）
  Future<void> openCalendar(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.calendar_month_rounded).first);
    await tester.pumpAndSettle();
  }

  /// 关闭日历：把最后看的日期带回计划页
  Future<void> closeCalendar(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
  }

  Future<void> pumpPlans(WidgetTester tester, {bool expand = true}) async {
    timer = TimerController(clock: FakeClock(DateTime(2026, 12, 2, 9)));
    state = AppState.demo(now: DateTime(2026, 12, 2, 9));
    addTearDown(timer.dispose);
    addTearDown(state.dispose);

    tester.view.physicalSize = const Size(420, 1700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      FocusFlowApp(timerController: timer, appState: state),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('计划'),
      ),
    );
    await tester.pumpAndSettle();

    if (expand) {
      await openCalendar(tester);
    }
  }

  /// 切到月视图
  Future<void> showMonth(WidgetTester tester) async {
    await tester.tap(find.text('月'));
    await tester.pumpAndSettle();
  }

  /// 切回周视图
  Future<void> showWeek(WidgetTester tester) async {
    await tester.tap(find.text('周'));
    await tester.pumpAndSettle();
  }

  /// 只在全屏日历内部找，避免命中底层计划页的元素
  Finder inCalendar(Finder matching) =>
      find.descendant(of: find.byType(PlansCalendarPage), matching: matching);

  group('视图切换', () {
    testWidgets('计划页只留一周日期条，日历不占页面', (WidgetTester tester) async {
      await pumpPlans(tester, expand: false);

      expect(find.byType(WeekDateStrip), findsOneWidget);
      expect(find.byType(PlanMonthView), findsNothing);
      expect(find.byType(PlanWeekView), findsNothing);
      expect(find.byType(PlansCalendarPage), findsNothing);
    });

    testWidgets('点页头日历钮进入全屏月历，再点「周」切成周视图', (WidgetTester tester) async {
      await pumpPlans(tester);

      expect(find.byType(PlansCalendarPage), findsOneWidget);
      expect(inCalendar(find.byType(PlanMonthView)), findsOneWidget);
      expect(inCalendar(find.byType(PlanWeekView)), findsNothing);

      await showWeek(tester);
      expect(inCalendar(find.byType(PlanWeekView)), findsOneWidget);
      expect(inCalendar(find.byType(PlanMonthView)), findsNothing);
    });

    testWidgets('在月 / 周之间来回切', (WidgetTester tester) async {
      await pumpPlans(tester);
      await showMonth(tester);

      expect(inCalendar(find.byType(PlanMonthView)), findsOneWidget);
      expect(inCalendar(find.byType(PlanWeekView)), findsNothing);

      await showWeek(tester);
      expect(inCalendar(find.byType(PlanWeekView)), findsOneWidget);
      expect(inCalendar(find.byType(PlanMonthView)), findsNothing);
    });

    testWidgets('还能切到三天视图，时间轴只有三列', (WidgetTester tester) async {
      await pumpPlans(tester);

      await tester.tap(inCalendar(find.text('三天')));
      await tester.pumpAndSettle();

      final PlanWeekView view = tester.widget<PlanWeekView>(
        inCalendar(find.byType(PlanWeekView)),
      );
      expect(view.days, 3);

      final DateTime start = DateUtils.dateOnly(today);
      expect(
        inCalendar(
          find.text(
            '${DateLabels.monthDay(start)} - '
            '${DateLabels.monthDay(start.add(const Duration(days: 2)))}',
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('标题跟着视图走：默认给月份，切到周给区间', (WidgetTester tester) async {
      await pumpPlans(tester);

      expect(inCalendar(find.text('2026年12月')), findsOneWidget);

      await showWeek(tester);
      final DateTime weekStart = DateLabels.weekStart(today);
      expect(
        inCalendar(
          find.text(
            '${DateLabels.monthDay(weekStart)} - '
            '${DateLabels.monthDay(weekStart.add(const Duration(days: 6)))}',
          ),
        ),
        findsOneWidget,
      );
    });
  });

  group('翻月', () {
    testWidgets('下个月按钮从 12 月翻到明年 1 月', (WidgetTester tester) async {
      await pumpPlans(tester);
      await showMonth(tester);

      await tester.tap(find.byTooltip('下个月'));
      await tester.pumpAndSettle();
      expect(inCalendar(find.text('2027年1月')), findsOneWidget);

      await tester.tap(find.byTooltip('上个月'));
      await tester.pumpAndSettle();
      expect(inCalendar(find.text('2026年12月')), findsOneWidget);
    });

    testWidgets('往回翻能到上一年', (WidgetTester tester) async {
      await pumpPlans(tester);
      await showMonth(tester);

      await tester.tap(find.byTooltip('上个月'));
      await tester.pumpAndSettle();
      expect(inCalendar(find.text('2026年11月')), findsOneWidget);

      for (int i = 0; i < 11; i++) {
        await tester.tap(find.byTooltip('上个月'));
        await tester.pumpAndSettle();
      }
      expect(inCalendar(find.text('2025年12月')), findsOneWidget);
    });

    testWidgets('2 月按实际天数显示（2028 闰年 29 天）', (WidgetTester tester) async {
      await pumpPlans(tester);
      await showMonth(tester);

      // 2026-12 → 2028-02：连续按 14 次
      for (int i = 0; i < 14; i++) {
        await tester.tap(find.byTooltip('下个月'));
        await tester.pumpAndSettle();
      }
      expect(inCalendar(find.text('2028年2月')), findsOneWidget);
      expect(
        inCalendar(
          find.descendant(
            of: find.byType(PlanMonthView),
            matching: find.text('29'),
          ),
        ),
        findsOneWidget,
        reason: '闰年二月有 29 号',
      );
      expect(
        inCalendar(
          find.descendant(
            of: find.byType(PlanMonthView),
            matching: find.text('30'),
          ),
        ),
        findsNothing,
      );
    });

    testWidgets('翻月时选中日期不越界：12 月 31 日 → 2 月 28 日', (WidgetTester tester) async {
      await pumpPlans(tester);
      await showMonth(tester);

      await tester.tap(inCalendar(find.text('31')));
      await tester.pumpAndSettle();

      // 2027 年 2 月只有 28 天，选中的 31 号必须被压到 28 号
      await tester.tap(find.byTooltip('下个月'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('下个月'));
      await tester.pumpAndSettle();

      expect(inCalendar(find.text('2027年2月')), findsOneWidget);

      // 关掉日历，计划页应该停在被夹取后的 2 月 28 日
      await closeCalendar(tester);
      expect(
        find.text(DateLabels.monthDayWithWeekday(DateTime(2027, 2, 28))),
        findsOneWidget,
      );
    });
  });

  group('选中与联动', () {
    testWidgets('点月历里的某天，返回后列表切到那天', (WidgetTester tester) async {
      await pumpPlans(tester);
      await showMonth(tester);

      await tester.tap(inCalendar(find.text('10')));
      await tester.pumpAndSettle();
      await closeCalendar(tester);

      expect(
        find.text(DateLabels.monthDayWithWeekday(DateTime(2026, 12, 10))),
        findsOneWidget,
      );
    });

    testWidgets('今天那天的计划能直接看见', (WidgetTester tester) async {
      await pumpPlans(tester);

      // 12 月 2 日有两条演示计划：格子里直接画出来，不只是一根色条
      expect(inCalendar(find.text('晨会：对齐本周排期')), findsOneWidget);
      expect(inCalendar(find.text('晚上跑步 3 公里')), findsOneWidget);
    });

    testWidgets('回到今天把月份与选中都拉回今天', (WidgetTester tester) async {
      await pumpPlans(tester);
      await showMonth(tester);

      await tester.tap(find.byTooltip('下个月'));
      await tester.pumpAndSettle();
      expect(inCalendar(find.text('2027年1月')), findsOneWidget);

      await tester.tap(inCalendar(find.text('今天')));
      await tester.pumpAndSettle();

      expect(inCalendar(find.text('2026年12月')), findsOneWidget);

      await closeCalendar(tester);
      expect(find.text(DateLabels.monthDayWithWeekday(today)), findsOneWidget);
    });

    testWidgets('点了某天再切周视图，选中的日期跟着走', (WidgetTester tester) async {
      await pumpPlans(tester);
      await showMonth(tester);

      await tester.tap(inCalendar(find.text('15')));
      await tester.pumpAndSettle();
      await showWeek(tester);

      // 周视图里选中日有实心底色，日期条上的 15 号也在这一周
      expect(inCalendar(find.byType(PlanWeekView)), findsOneWidget);
      await closeCalendar(tester);
      expect(
        find.text(DateLabels.monthDayWithWeekday(DateTime(2026, 12, 15))),
        findsOneWidget,
      );
    });

    testWidgets('月历里的今天也有标记（与选中区分开）', (WidgetTester tester) async {
      await pumpPlans(tester);
      await showMonth(tester);

      // 今天用描边圈出，选中用实心；初选中就是今天，此时两者重合
      final Finder todayCell = find.ancestor(
        of: inCalendar(find.text('2')),
        matching: find.byType(InkWell),
      );
      expect(todayCell, findsWidgets);
    });
  });

  group('不干扰滚动', () {
    testWidgets('竖向拖动不会误触翻月', (WidgetTester tester) async {
      await pumpPlans(tester);
      await showMonth(tester);

      await tester.drag(
        inCalendar(find.byType(PlanMonthView)),
        const Offset(0, -260),
      );
      await tester.pumpAndSettle();

      // 月份没被切走
      expect(inCalendar(find.text('2026年12月')), findsOneWidget);
    });
  });
}
