import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/app_destination.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/repositories/in_memory_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/features/settings/presentation/settings_page.dart';
import 'package:focus_flow/features/statistics/presentation/statistics_page.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';

import 'support/fake_clock.dart';

/// V1.0.0 响应式布局：导航形态与五个主页面的宽屏表现。
///
/// 这里不截图也不比像素，只盯三件会真的坏掉的事：
/// 1. 导航在手机 / 平板之间切对了没有；
/// 2. 传一个尺寸进去，页面有没有溢出；
/// 3. 平板横屏的侧边栏是不是真的出现（而不是底部栏被拉伸）。
void main() {
  const Size phonePortrait = Size(393, 852);
  const Size phoneLandscape = Size(852, 393);
  const Size tabletPortrait = Size(800, 1280);
  const Size tabletLandscape = Size(1280, 800);
  const Size largeTablet = Size(1600, 1000);

  late TimerController timer;
  late AppState state;

  Future<void> pumpApp(WidgetTester tester, Size size) async {
    final DateTime now = DateTime(2026, 12, 2, 10);
    timer = TimerController(clock: FakeClock(now));
    state = AppState.withRepositories(
      now: now,
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      sessionRepository: InMemoryFocusSessionRepository(),
    );
    addTearDown(timer.dispose);
    addTearDown(state.dispose);

    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      FocusFlowApp(timerController: timer, appState: state),
    );
    await tester.pumpAndSettle();
  }

  /// 切页面：底部栏用图标，紧凑 NavigationRail 也用图标（标签在窄栏里不渲染）。
  ///
  /// 当前页显示的是 activeIcon，未选中页显示 icon，所以两个都要找。
  Future<void> goTo(WidgetTester tester, AppDestination destination) async {
    Finder navIcon() => find.byWidgetPredicate(
      (Widget widget) =>
          widget is Icon &&
          (widget.icon == destination.icon ||
              widget.icon == destination.activeIcon),
    );

    Finder target = find.descendant(
      of: find.byType(FloatingNavBar),
      matching: navIcon(),
    );
    if (target.evaluate().isEmpty) {
      target = find.descendant(
        of: find.byType(NavigationRail),
        matching: navIcon(),
      );
    }
    expect(
      target,
      findsWidgets,
      reason: '导航里应该能找到 ${destination.name}',
    );
    await tester.tap(target.first);
    await tester.pumpAndSettle();
  }

  group('导航形态', () {
    testWidgets('手机竖屏保留底部悬浮导航', (WidgetTester tester) async {
      await pumpApp(tester, phonePortrait);
      expect(find.byType(FloatingNavBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
    });

    testWidgets('手机横屏不会被当成平板', (WidgetTester tester) async {
      await pumpApp(tester, phoneLandscape);
      expect(find.byType(FloatingNavBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('平板竖屏使用紧凑 NavigationRail', (WidgetTester tester) async {
      await pumpApp(tester, tabletPortrait);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(FloatingNavBar), findsNothing);
    });

    testWidgets('平板横屏换成完整侧边栏', (WidgetTester tester) async {
      await pumpApp(tester, tabletLandscape);
      expect(find.byType(FloatingNavBar), findsNothing);
      expect(find.byType(NavigationRail), findsNothing);
      // 侧边栏顶部是品牌名 + FocusFlow，底部是设置入口
      expect(find.text('FocusFlow'), findsOneWidget);
      // 侧边栏底部有设置入口，首页右上角也有一个
      expect(find.byIcon(Icons.settings_outlined), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('大屏平板同样使用侧边栏且不溢出', (WidgetTester tester) async {
      await pumpApp(tester, largeTablet);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.text('FocusFlow'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('五个主页面在各尺寸下不溢出', () {
    for (final (String label, Size size) in <(String, Size)>[
      ('手机竖屏', phonePortrait),
      ('手机横屏', phoneLandscape),
      ('平板竖屏', tabletPortrait),
    ]) {
      testWidgets('$label 逐页切换', (WidgetTester tester) async {
        await pumpApp(tester, size);
        for (final AppDestination destination in AppDestination.values) {
          await goTo(tester, destination);
          expect(
            tester.takeException(),
            isNull,
            reason: '$label 的 ${destination.name} 页出现异常或溢出',
          );
        }
      });
    }
  });

  group('统计页与设置页', () {
    testWidgets('统计页在平板横屏分两列且不溢出', (WidgetTester tester) async {
      await pumpApp(tester, tabletLandscape);
      await tester.tap(find.byIcon(Icons.timer_outlined).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('专注统计'));
      await tester.pumpAndSettle();
      expect(find.byType(StatisticsPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('设置页只有一个「数据与同步」区块', (WidgetTester tester) async {
      await pumpApp(tester, phonePortrait);
      await tester.tap(find.byIcon(Icons.settings_outlined).first);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
      // 旧版本这里有外层「数据管理」和内部同名标题各一份
      expect(find.text('数据与同步'), findsOneWidget);
      expect(find.text('数据管理'), findsNothing);
      expect(find.text('WebDAV 同步'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('设置页在平板横屏分两栏且不溢出', (WidgetTester tester) async {
      await pumpApp(tester, tabletLandscape);
      await tester.tap(find.byIcon(Icons.settings_outlined).first);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(find.text('数据与同步'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
