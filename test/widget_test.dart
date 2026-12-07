import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/navigation/main_shell.dart';
import 'package:focus_flow/app/state/app_scope.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/features/home/presentation/home_page.dart';
import 'package:focus_flow/features/plans/presentation/plans_page.dart';
import 'package:focus_flow/features/tasks/presentation/tasks_page.dart';

/// 用一块较高的手机尺寸画布启动应用，保证首屏内容都能完成布局。
Future<void> pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(const FocusFlowApp());
  await tester.pumpAndSettle();
}

/// 底部导航栏中的某一项（避免和页面标题重名）
Finder navItem(String label) => find.descendant(
  of: find.byType(FloatingNavBar),
  matching: find.text(label),
);

void main() {
  testWidgets('启动后默认进入首页，五个导航入口齐全', (WidgetTester tester) async {
    await pumpApp(tester);

    expect(find.byType(HomePage), findsOneWidget);
    expect(navItem('首页'), findsOneWidget);
    expect(navItem('计划'), findsOneWidget);
    expect(navItem('四象限'), findsOneWidget);
    expect(navItem('收集箱'), findsOneWidget);
    expect(navItem('计时'), findsOneWidget);

    // 首页核心区块：只放计划与概览，不放计时器
    expect(find.text('今日计划'), findsOneWidget);
    expect(find.text('今日完成情况'), findsOneWidget);
  });

  testWidgets('可以切换到计划页 / 四象限 / 收集箱 / 计时页', (WidgetTester tester) async {
    await pumpApp(tester);

    await tester.tap(navItem('计划'));
    await tester.pumpAndSettle();
    expect(find.byType(PlansPage), findsOneWidget);
    expect(find.text('回到今天'), findsOneWidget);
    expect(find.text('添加计划'), findsOneWidget);

    await tester.tap(navItem('四象限'));
    await tester.pumpAndSettle();
    expect(find.text('重要且紧急'), findsOneWidget);
    expect(find.text('不重要且不紧急'), findsOneWidget);

    await tester.tap(navItem('收集箱'));
    await tester.pumpAndSettle();
    expect(find.text('先收集，不评价'), findsOneWidget);

    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();
    expect(find.text('新建计时项'), findsWidgets);

    await tester.tap(navItem('首页'));
    await tester.pumpAndSettle();
    expect(find.text('今日计划'), findsOneWidget);
  });

  testWidgets('计时页右上角的统计圆钮可以进入统计页', (WidgetTester tester) async {
    await pumpApp(tester);

    // V0.5.0 起统计入口在计时页，首页不再有统计圆钮
    expect(
      find.descendant(
        of: find.byType(HomePage),
        matching: find.byIcon(Icons.insights_rounded),
      ),
      findsNothing,
    );

    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(TasksPage),
        matching: find.byIcon(Icons.insights_rounded),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('累计专注'), findsOneWidget);
    expect(find.text('专注趋势'), findsOneWidget);

    // 二级页面，返回后回到计时页
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(TasksPage), findsOneWidget);
  });

  testWidgets('可以切换浅色与深色主题', (WidgetTester tester) async {
    await pumpApp(tester);

    Brightness currentBrightness() =>
        Theme.of(tester.element(find.byType(MainShell))).brightness;

    // 默认跟随系统，测试环境为浅色
    expect(currentBrightness(), Brightness.light);

    await tester.tap(
      find.descendant(
        of: find.byType(HomePage),
        matching: find.byIcon(Icons.dark_mode_outlined),
      ),
    );
    await tester.pumpAndSettle();
    expect(currentBrightness(), Brightness.dark);

    await tester.tap(
      find.descendant(
        of: find.byType(HomePage),
        matching: find.byIcon(Icons.light_mode_outlined),
      ),
    );
    await tester.pumpAndSettle();
    expect(currentBrightness(), Brightness.light);
  });

  testWidgets('可以勾选今天的计划', (WidgetTester tester) async {
    await pumpApp(tester);

    // 首页列的是「计划」，计时项只在计时页出现
    const String title = '晨会：对齐本周排期';
    final Finder plan = find.descendant(
      of: find.byType(HomePage),
      matching: find.text(title),
    );
    expect(plan, findsOneWidget);

    final state = AppScope.of(tester.element(find.byType(HomePage)));
    final entry = state.todayPlans.singleWhere((entry) => entry.title == title);
    final row = find.byKey(ValueKey(entry.id));
    final checkbox = find.descendant(of: row, matching: find.byType(Checkbox));
    expect(tester.widget<Checkbox>(checkbox).value, isFalse);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();

    expect(tester.widget<Checkbox>(checkbox).value, isTrue);
    expect(state.planById(entry.id)?.status, PlanStatus.completed);
    expect(
      tester.widget<Text>(plan).style?.decoration,
      TextDecoration.lineThrough,
    );
  });
}
