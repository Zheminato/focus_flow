import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/plans/presentation/widgets/add_plan_card.dart';
import 'package:focus_flow/features/plans/presentation/widgets/month_calendar.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_date_section.dart';
import 'package:focus_flow/features/plans/presentation/widgets/week_date_strip.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/shared/utils/date_labels.dart';

import 'support/fake_clock.dart';

/// 计划页的折叠月历：只负责换日期，有计划的日子打点。
///
/// 加它的原因很实际：只留一周日期条时，跳到三周后必须先点进全屏日历再
/// 退出来，换一天要两步；整月常驻又太占地方。折中是「一条月份栏 + 按需
/// 摊开」，选完立刻收起。
void main() {
  late TimerController timer;
  late AppState state;

  final DateTime today = DateTime(2026, 12, 2);

  Future<void> pumpPlans(
    WidgetTester tester, {
    Size size = const Size(420, 1700),
    double dpr = 1.0,
  }) async {
    timer = TimerController(clock: FakeClock(DateTime(2026, 12, 2, 9)));
    state = AppState.demo(now: DateTime(2026, 12, 2, 9));
    addTearDown(timer.dispose);
    addTearDown(state.dispose);

    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      FocusFlowApp(timerController: timer, appState: state),
    );
    await tester.pumpAndSettle();

    if (size.shortestSide / dpr >= 700) {
      // 平板导航在侧栏，不在底部悬浮条；侧栏在页面树里排在正文前面
      await tester.tap(find.text('计划').first);
    } else {
      await tester.tap(
        find.descendant(
          of: find.byType(FloatingNavBar),
          matching: find.text('计划'),
        ),
      );
    }
    await tester.pumpAndSettle();
  }

  /// 点月份栏摊开整月
  Future<void> expand(WidgetTester tester) async {
    await tester.tap(find.text(DateLabels.monthTitle(today)));
    await tester.pumpAndSettle();
  }

  /// 某一天的格子（只在月历里找）
  Finder dayCell(int day) => find.ancestor(
    of: find.descendant(
      of: find.byType(MonthCalendar),
      matching: find.text('$day'),
    ),
    matching: find.byType(InkWell),
  );

  /// 格子里那颗 4×4 的小圆点是否上色（上色 = 那天有计划）
  bool hasDot(WidgetTester tester, Finder cell) {
    final Iterable<Container> dots = tester
        .widgetList<Container>(
          find.descendant(of: cell, matching: find.byType(Container)),
        )
        .where(
          (Container c) =>
              c.constraints?.maxWidth == 4 && c.constraints?.maxHeight == 4,
        );
    if (dots.isEmpty) {
      return false;
    }
    final BoxDecoration decoration = dots.last.decoration! as BoxDecoration;
    return decoration.color != null && decoration.color != Colors.transparent;
  }

  testWidgets('默认只显示一周日期条，点月份栏才摊开整月', (WidgetTester tester) async {
    await pumpPlans(tester);

    expect(find.byType(WeekDateStrip), findsOneWidget);
    expect(find.byType(MonthCalendar), findsNothing);

    await expand(tester);

    expect(find.byType(MonthCalendar), findsOneWidget);
    // 两种形态互相替换：摊开后不再叠一条周日期条
    expect(find.byType(WeekDateStrip), findsNothing);
  });

  testWidgets('有计划的日子在日期底下打点，没计划的不打', (WidgetTester tester) async {
    await pumpPlans(tester);
    await expand(tester);

    // 12 月 2 日的演示数据里有两条计划
    expect(hasDot(tester, dayCell(2)), isTrue);

    final int emptyDay = List<int>.generate(31, (int i) => i + 1).firstWhere(
      (int d) => state.plansOn(DateTime(2026, 12, d)).isEmpty,
      orElse: () => 0,
    );
    expect(emptyDay, isNot(0), reason: '演示数据应该留出空白日子');
    expect(hasDot(tester, dayCell(emptyDay)), isFalse);
  });

  testWidgets('点某一天：列表切过去，月历自动收起', (WidgetTester tester) async {
    await pumpPlans(tester);
    await expand(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(MonthCalendar),
        matching: find.text('10'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(DateLabels.monthDayWithWeekday(DateTime(2026, 12, 10))),
      findsOneWidget,
    );
    // 换完日期就该回到「这一天有什么」
    expect(find.byType(MonthCalendar), findsNothing);
    expect(find.byType(WeekDateStrip), findsOneWidget);
  });

  testWidgets('月份栏能翻月，翻月不改选中日期', (WidgetTester tester) async {
    await pumpPlans(tester);
    await expand(tester);

    await tester.tap(find.byTooltip('下个月'));
    await tester.pumpAndSettle();

    expect(find.text('2027年1月'), findsOneWidget);
    // 只是翻看，选中仍是今天
    expect(find.text(DateLabels.monthDayWithWeekday(today)), findsOneWidget);

    await tester.tap(find.byTooltip('上个月'));
    await tester.pumpAndSettle();
    expect(find.text('2026年12月'), findsOneWidget);
  });

  testWidgets('月历里的「今天」把日期与月份一起拉回今天', (WidgetTester tester) async {
    await pumpPlans(tester);
    await expand(tester);

    await tester.tap(find.byTooltip('下个月'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('今天'));
    await tester.pumpAndSettle();

    expect(find.byType(MonthCalendar), findsNothing);
    expect(find.text('2026年12月'), findsOneWidget);
    expect(find.text(DateLabels.monthDayWithWeekday(today)), findsOneWidget);
  });

  testWidgets('平板横屏中等宽度使用居中单列，不硬挤双列', (WidgetTester tester) async {
    // 与用户的平板一致：3200×2136 / 440dpi ≈ 1164×777dp
    await pumpPlans(tester, size: const Size(3200, 2136), dpr: 2.75);

    // 侧栏去掉后内容区约 915dp：不足 1120，走居中单列，内容最大 760dp
    expect(tester.getSize(find.byType(PlanDateSection)).width, closeTo(760, 1));
    // 添加按钮在日期选择区下面，而不是被挤到右边孤零零一条
    expect(
      tester.getTopLeft(find.byType(AddPlanCard)).dy,
      greaterThan(tester.getBottomLeft(find.byType(PlanDateSection)).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('收起月历时保留选中的那一个月', (WidgetTester tester) async {
    await pumpPlans(tester);
    await expand(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(MonthCalendar),
        matching: find.text('10'),
      ),
    );
    await tester.pumpAndSettle();

    // 收起后月份栏跟着选中日走，不再停在今天所在月
    expect(find.text('2026年12月'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(WeekDateStrip),
        matching: find.text('10'),
      ),
      findsOneWidget,
    );
  });
}
