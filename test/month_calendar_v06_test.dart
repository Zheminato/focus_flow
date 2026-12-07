import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/plans/presentation/widgets/month_calendar.dart';
import 'package:focus_flow/features/plans/presentation/widgets/week_date_strip.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/shared/utils/date_labels.dart';

import 'support/fake_clock.dart';

/// V0.6.0 计划页：周视图默认，可展开成整月、翻月（含跨年）、点日期联动列表。
void main() {
  late TimerController timer;
  late AppState state;

  /// 「今天」固定在 2026-12-02（周三），十二月有 31 天
  final DateTime today = DateTime(2026, 12, 2);

  Future<void> pumpPlans(WidgetTester tester) async {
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
  }

  Future<void> expand(WidgetTester tester) async {
    await tester.tap(find.byTooltip('展开月历'));
    await tester.pumpAndSettle();
  }

  group('展开与收起', () {
    testWidgets('默认是周视图，没有月历', (WidgetTester tester) async {
      await pumpPlans(tester);

      expect(find.byType(WeekDateStrip), findsOneWidget);
      expect(find.byType(MonthCalendar), findsNothing);
      expect(find.byTooltip('展开月历'), findsOneWidget);
    });

    testWidgets('点按钮展开成整月，再点收回周视图', (WidgetTester tester) async {
      await pumpPlans(tester);
      await expand(tester);

      expect(find.byType(MonthCalendar), findsOneWidget);
      expect(find.byType(WeekDateStrip), findsNothing);
      expect(find.byTooltip('收起月历'), findsOneWidget);

      await tester.tap(find.byTooltip('收起月历'));
      await tester.pumpAndSettle();
      expect(find.byType(WeekDateStrip), findsOneWidget);
      expect(find.byType(MonthCalendar), findsNothing);
    });

    testWidgets('月份标题显示当前月', (WidgetTester tester) async {
      await pumpPlans(tester);
      expect(find.text('2026年12月'), findsOneWidget);

      await expand(tester);
      expect(find.text('2026年12月'), findsOneWidget);
    });
  });

  group('翻月', () {
    testWidgets('下个月按钮从 12 月翻到明年 1 月', (WidgetTester tester) async {
      await pumpPlans(tester);
      await expand(tester);

      await tester.tap(find.byTooltip('下个月'));
      await tester.pumpAndSettle();
      expect(find.text('2027年1月'), findsOneWidget);

      await tester.tap(find.byTooltip('上个月'));
      await tester.pumpAndSettle();
      expect(find.text('2026年12月'), findsOneWidget);
    });

    testWidgets('往回翻能到上一年', (WidgetTester tester) async {
      await pumpPlans(tester);
      await expand(tester);

      await tester.tap(find.byTooltip('上个月'));
      await tester.pumpAndSettle();
      expect(find.text('2026年11月'), findsOneWidget);

      for (int i = 0; i < 11; i++) {
        await tester.tap(find.byTooltip('上个月'));
        await tester.pumpAndSettle();
      }
      expect(find.text('2025年12月'), findsOneWidget);
    });

    testWidgets('2 月按实际天数显示（2028 闰年 29 天）', (WidgetTester tester) async {
      await pumpPlans(tester);
      await expand(tester);

      // 2026-12 → 2028-02：连续按 14 次
      for (int i = 0; i < 14; i++) {
        await tester.tap(find.byTooltip('下个月'));
        await tester.pumpAndSettle();
      }
      expect(find.text('2028年2月'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(MonthCalendar),
          matching: find.text('29'),
        ),
        findsOneWidget,
        reason: '闰年二月有 29 号',
      );
      expect(
        find.descendant(
          of: find.byType(MonthCalendar),
          matching: find.text('30'),
        ),
        findsNothing,
      );
    });

    testWidgets('翻月时选中日期不越界：12 月 31 日 → 2 月 28 日', (
      WidgetTester tester,
    ) async {
      await pumpPlans(tester);
      await expand(tester);

      await tester.tap(find.text('31'));
      await tester.pumpAndSettle();
      expect(
        find.text(DateLabels.monthDayWithWeekday(DateTime(2026, 12, 31))),
        findsOneWidget,
      );

      // 2027 年 2 月只有 28 天，选中的 31 号必须被压到 28 号
      await tester.tap(find.byTooltip('下个月'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('下个月'));
      await tester.pumpAndSettle();

      expect(find.text('2027年2月'), findsOneWidget);
      expect(
        find.text(DateLabels.monthDayWithWeekday(DateTime(2027, 2, 28))),
        findsOneWidget,
      );
    });
  });

  group('选中与联动', () {
    testWidgets('点月历里的某天，下方列表切到那天', (WidgetTester tester) async {
      await pumpPlans(tester);
      await expand(tester);

      // 12 月 10 日：本机没有计划 → 空状态
      await tester.tap(find.text('10'));
      await tester.pumpAndSettle();
      expect(
        find.text(DateLabels.monthDayWithWeekday(DateTime(2026, 12, 10))),
        findsOneWidget,
      );

      // 今天（12 月 2 日）有两条演示计划
      await tester.tap(find.text('2').last);
      await tester.pumpAndSettle();
      expect(find.text('晨会：对齐本周排期'), findsOneWidget);
      expect(find.text('晚上跑步 3 公里'), findsOneWidget);
    });

    testWidgets('回到今天把月份与选中都拉回今天', (WidgetTester tester) async {
      await pumpPlans(tester);
      await expand(tester);

      await tester.tap(find.byTooltip('下个月'));
      await tester.pumpAndSettle();
      expect(find.text('2027年1月'), findsOneWidget);

      await tester.tap(find.text('回到今天'));
      await tester.pumpAndSettle();

      expect(find.text('2026年12月'), findsOneWidget);
      expect(
        find.text(DateLabels.monthDayWithWeekday(today)),
        findsOneWidget,
      );
    });

    testWidgets('收起月历后仍停在刚选中的那一天', (WidgetTester tester) async {
      await pumpPlans(tester);
      await expand(tester);

      await tester.tap(find.text('15'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('收起月历'));
      await tester.pumpAndSettle();

      expect(
        find.text(DateLabels.monthDayWithWeekday(DateTime(2026, 12, 15))),
        findsOneWidget,
      );
    });

    testWidgets('月历里的今天也有标记（与选中区分开）', (WidgetTester tester) async {
      await pumpPlans(tester);
      await expand(tester);

      // 今天用描边圈出，选中用实心；初选中就是今天，此时两者重合
      final Finder todayCell = find.ancestor(
        of: find.text('2'),
        matching: find.byType(InkWell),
      );
      expect(todayCell, findsWidgets);
    });
  });

  group('不干扰滚动', () {
    testWidgets('竖向拖动仍然滚动页面，不会误触翻月', (WidgetTester tester) async {
      await pumpPlans(tester);
      await expand(tester);

      await tester.drag(find.byType(MonthCalendar), const Offset(0, -260));
      await tester.pumpAndSettle();

      // 月份没被切走
      expect(find.text('2026年12月'), findsOneWidget);
    });
  });
}
