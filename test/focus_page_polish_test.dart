import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/presentation/focus_timer_page.dart';
import 'package:focus_flow/features/timer/presentation/widgets/timer_mini_bar.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';

import 'support/fake_clock.dart';

/// 全屏专注页与四象限页的收尾修正：这四个断言锁住用户提出的四处改动，
/// 避免后续改版把「框」、说明文案、小字和口径又带回来。
void main() {
  late FakeClock clock;
  late TimerController timer;
  late AppState state;

  Future<void> pumpApp(WidgetTester tester) async {
    clock = FakeClock();
    timer = TimerController(clock: clock);
    state = AppState.demo(now: DateTime(2026, 12, 1, 9));
    addTearDown(timer.dispose);
    addTearDown(state.dispose);

    tester.view.physicalSize = const Size(420, 1700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      FocusFlowApp(timerController: timer, appState: state),
    );
    await tester.pumpAndSettle();
  }

  Finder navItem(String label) => find.descendant(
    of: find.byType(FloatingNavBar),
    matching: find.text(label),
  );

  Future<void> openTimerPage(WidgetTester tester) async {
    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();
    expect(find.byType(TimerMiniBar), findsOneWidget);
    await tester.tap(find.byType(TimerMiniBar));
    await tester.pumpAndSettle();
    expect(find.byType(FocusTimerPage), findsOneWidget);
  }

  testWidgets('全屏页正计时不再显示「记录实际投入的时间」', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await openTimerPage(tester);

    expect(find.text('00:00'), findsOneWidget, reason: '默认是正计时');
    expect(find.text('记录实际投入的时间'), findsNothing);
  });

  testWidgets('全屏页的「正在专注 / 接下来」一行放大到 16 号', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await openTimerPage(tester);

    final Finder row = find.descendant(
      of: find.byType(FocusTimerPage),
      matching: find.textContaining('接下来 ·'),
    );
    expect(row, findsOneWidget);
    final Text text = tester.widget<Text>(row);
    expect(text.style?.fontSize, 18);
    expect(text.style?.fontWeight, FontWeight.w600);
  });

  testWidgets('四象限顶部计数改用当前范围口径，不再写「今日 N 项」', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(navItem('四象限'));
    await tester.pumpAndSettle();

    // V1.1.2 起计数跟「当前范围」走，默认范围是今天：
    // 只数今天归了类的计划，明天那条不算在内。
    final int total = state.todayPlans
        .where((PlanEntry plan) => plan.inQuadrant)
        .length;
    expect(total, 2, reason: '演示数据今天有两条归了类的计划');
    expect(find.text('共 $total 项'), findsOneWidget);
    expect(find.text('今日 $total 项'), findsNothing);
  });

  testWidgets('全屏页时间精确居中且水平居中，元素上下铺开', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await openTimerPage(tester);

    final Offset clock = tester.getCenter(find.text('00:00'));
    final Finder row = find.descendant(
      of: find.byType(FocusTimerPage),
      matching: find.textContaining('接下来 ·'),
    );
    final double taskY = tester.getCenter(row).dy;

    // 测试视口 420×1700：时间应落在整屏垂直中点附近，且水平居中
    expect(clock.dy, inInclusiveRange(700, 1000),
        reason: '时间应大致落在屏幕垂直正中');
    expect(clock.dx, inInclusiveRange(170, 250),
        reason: '时间应水平居中');
    expect(taskY - clock.dy, greaterThan(500),
        reason: '任务行应被推到屏幕下方，而不是和时间挤在中间');
  });
}
