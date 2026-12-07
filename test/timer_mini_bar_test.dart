import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/features/home/presentation/home_page.dart';
import 'package:focus_flow/features/tasks/presentation/tasks_page.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/presentation/focus_timer_page.dart';
import 'package:focus_flow/features/timer/presentation/widgets/timer_mini_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';

import 'support/fake_clock.dart';

/// 计时器的位置：首页不放，计时页底部常驻迷你条，点进去是全屏专注页。
void main() {
  late FakeClock clock;
  late TimerController timer;
  late AppState state;

  Future<void> pumpApp(WidgetTester tester) async {
    clock = FakeClock(DateTime(2026, 12, 1, 9));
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

  testWidgets('首页只有计划与概览，没有计时器', (WidgetTester tester) async {
    await pumpApp(tester);

    expect(find.byType(HomePage), findsOneWidget);
    expect(find.text('今日计划'), findsOneWidget);
    expect(find.text('今日完成情况'), findsOneWidget);
    // 计时器的数字、模式、开始按钮都不该出现在首页
    expect(find.text('00:00'), findsNothing);
    expect(find.text('开始专注'), findsNothing);
    expect(find.text('正计时'), findsNothing);
  });

  testWidgets('计时页底部常驻迷你条，点它进入全屏专注页', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();

    expect(find.byType(TasksPage), findsOneWidget);
    expect(find.byType(TimerMiniBar), findsOneWidget);

    await tester.tap(find.byType(TimerMiniBar));
    await tester.pumpAndSettle();

    expect(find.byType(FocusTimerPage), findsOneWidget);
    expect(find.text('专注'), findsOneWidget);
    expect(find.text('开始专注'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(FocusTimerPage), findsNothing);
    expect(find.byType(TimerMiniBar), findsOneWidget);
  });

  testWidgets('迷你条上的播放按钮可以直接开始和暂停', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();

    Finder miniBarIcon(IconData icon) => find.descendant(
      of: find.byType(TimerMiniBar),
      matching: find.byIcon(icon),
    );

    await tester.tap(miniBarIcon(Icons.play_arrow_rounded));
    await tester.pump();
    expect(timer.status.name, 'running');

    await tester.tap(miniBarIcon(Icons.pause_rounded));
    await tester.pump();
    expect(timer.status.name, 'paused');
  });

  testWidgets('全屏页收起后计时仍在继续', (WidgetTester tester) async {
    await pumpApp(tester);
    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TimerMiniBar));
    await tester.pumpAndSettle();

    await tester.tap(find.text('开始专注'));
    await tester.pump();
    clock.advance(const Duration(seconds: 20));

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(timer.status.name, 'running');
    expect(timer.displaySeconds, 20);
  });
}
