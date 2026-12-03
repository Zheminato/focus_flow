import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/presentation/focus_timer_page.dart';
import 'package:focus_flow/features/timer/presentation/widgets/timer_mini_bar.dart';
import 'package:focus_flow/shared/models/task_item.dart';

import 'support/fake_clock.dart';

/// 全屏专注页的界面测试。
///
/// 计时器已从首页移到「计时」页：底部常驻迷你条，点进去才是完整计时界面。
/// 时间推进靠 [FakeClock]，只有「让 ticker 触发一次」才真的 pump 一秒，
/// 因此番茄钟的 25 分钟也能在毫秒级跑完。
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

  /// 切到计时页，再点底部迷你条进入全屏专注页
  Future<void> openTimerPage(WidgetTester tester) async {
    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();
    expect(find.byType(TimerMiniBar), findsOneWidget);
    await tester.tap(find.byType(TimerMiniBar));
    await tester.pumpAndSettle();
    expect(find.byType(FocusTimerPage), findsOneWidget);
  }

  /// 推进假时钟并让 ticker 触发一次
  Future<void> tick(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  testWidgets('手机计时条紧贴导航栏上方，不被双重留白抬高', (WidgetTester tester) async {
    await pumpApp(tester);
    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();

    // MainShell 已为底部导航留出 78dp，计时条只需在内容区底部再留 12dp。
    // 旧实现又加了 88dp，结果整条被抬到导航栏上方很远的位置。
    expect(
      tester.getBottomLeft(find.byType(TimerMiniBar)).dy,
      closeTo(1700 - 78 - 12, 0.5),
    );
  });

  testWidgets('默认是正计时，可切换到倒计时并选择时长', (WidgetTester tester) async {
    await pumpApp(tester);
    await openTimerPage(tester);

    expect(find.text('00:00'), findsOneWidget);

    await tester.tap(find.text('倒计时'));
    await tester.pumpAndSettle();
    expect(find.text('25:00'), findsOneWidget);

    await tester.tap(find.text('15 分钟'));
    await tester.pumpAndSettle();
    expect(find.text('15:00'), findsOneWidget);
  });

  testWidgets('开始后按真实经过时间走字', (WidgetTester tester) async {
    await pumpApp(tester);
    await openTimerPage(tester);

    await tester.tap(find.text('开始专注'));
    await tester.pump();

    clock.advance(const Duration(seconds: 30));
    await tick(tester);

    expect(find.text('00:30'), findsOneWidget);
    expect(find.text('暂停'), findsOneWidget);
  });

  testWidgets('暂停后时间不再变化，继续后接着走', (WidgetTester tester) async {
    await pumpApp(tester);
    await openTimerPage(tester);

    await tester.tap(find.text('开始专注'));
    await tester.pump();
    clock.advance(const Duration(seconds: 20));
    await tick(tester);
    expect(find.text('00:20'), findsOneWidget);

    await tester.tap(find.text('暂停'));
    await tester.pump();
    clock.advance(const Duration(minutes: 5));
    await tick(tester);
    expect(find.text('00:20'), findsOneWidget);

    await tester.tap(find.text('继续'));
    await tester.pump();
    clock.advance(const Duration(seconds: 10));
    await tick(tester);
    expect(find.text('00:30'), findsOneWidget);
  });

  testWidgets('切换页面不会打断计时', (WidgetTester tester) async {
    await pumpApp(tester);
    await openTimerPage(tester);

    await tester.tap(find.text('开始专注'));
    await tester.pump();
    clock.advance(const Duration(seconds: 45));
    await tick(tester);

    // 收起全屏页，回到五个主页面之间来回切
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    await tester.pumpAndSettle();

    await tester.tap(navItem('计划'));
    await tester.pumpAndSettle();
    clock.advance(const Duration(seconds: 15));

    await tester.tap(navItem('首页'));
    await tester.pumpAndSettle();

    await openTimerPage(tester);
    await tick(tester);

    expect(find.text('01:00'), findsOneWidget, reason: '切页面不应重置或暂停计时');
  });

  testWidgets('计时进行中切换模式会被拒绝并提示', (WidgetTester tester) async {
    await pumpApp(tester);
    await openTimerPage(tester);

    await tester.tap(find.text('开始专注'));
    await tester.pump();

    await tester.tap(find.text('番茄钟'));
    await tester.pump();
    expect(find.text('计时进行中，无法切换模式。'), findsOneWidget);
    expect(find.text('番茄钟'), findsOneWidget);
  });

  testWidgets('番茄钟工作结束进入休息，需要用户确认', (WidgetTester tester) async {
    await pumpApp(tester);
    await openTimerPage(tester);

    await tester.tap(find.text('番茄钟'));
    await tester.pumpAndSettle();
    expect(find.text('25:00'), findsOneWidget);

    await tester.tap(find.text('开始专注'));
    await tester.pump();

    clock.advance(const Duration(minutes: 25));
    await tick(tester);

    expect(find.text('本轮已完成'), findsOneWidget);
    expect(find.text('开始休息'), findsOneWidget);
    expect(find.text('已完成 1 轮'), findsOneWidget);

    // 不点按钮就不会自动进入下一阶段
    clock.advance(const Duration(minutes: 1));
    await tick(tester);
    expect(find.text('开始休息'), findsOneWidget);

    await tester.tap(find.text('开始休息'));
    await tester.pump();
    expect(find.text('05:00'), findsOneWidget);
    expect(find.textContaining('短休息'), findsOneWidget);
  });

  testWidgets('可以给计时器挑一项待办', (WidgetTester tester) async {
    await pumpApp(tester);
    await openTimerPage(tester);

    expect(find.textContaining('接下来 ·'), findsOneWidget);

    await tester.tap(find.textContaining('接下来 ·'));
    await tester.pumpAndSettle();
    expect(find.text('选择专注任务'), findsOneWidget);

    await tester.tap(find.text('散步 20 分钟，放松一下').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('接下来 · 散步 20 分钟'), findsOneWidget);
  });

  testWidgets('结束计时不会自动把待办标记为完成', (WidgetTester tester) async {
    await pumpApp(tester);
    await openTimerPage(tester);

    final TaskItem before = state.taskById('t01')!;
    expect(before.isDone, isFalse);

    await tester.tap(find.textContaining('接下来 ·'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成产品需求文档 v2').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('开始专注'));
    await tester.pump();
    clock.advance(const Duration(minutes: 5));
    await tick(tester);

    await tester.tap(find.text('结束本次'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('结束本次').last);
    await tester.pumpAndSettle();

    expect(state.taskById('t01')!.isDone, isFalse, reason: '专注结束不等于任务完成');
    expect(timer.status.name, 'finished');
  });
}
