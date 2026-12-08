import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/features/home/presentation/home_page.dart';
import 'package:focus_flow/features/plans/presentation/plans_page.dart';
import 'package:focus_flow/features/quadrants/presentation/quadrants_page.dart';

/// 首页与四象限显示的是「计划」；「计时项」只在计时页出现。
///
/// 演示数据：今天 2 条计划（晨会 09:30、晚上跑步 20:00）、明天 1 条（牙科复诊）；
/// 计时项 8 条，其中「完成产品需求文档 v2」「整理本周复盘笔记」等都不该露在这两页。
Future<void> pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(const FocusFlowApp());
  await tester.pumpAndSettle();
}

Finder navItem(String label) => find.descendant(
  of: find.byType(FloatingNavBar),
  matching: find.text(label),
);

void main() {
  testWidgets('首页列的是今天的计划，不是计时项', (WidgetTester tester) async {
    await pumpApp(tester);

    expect(
      find.descendant(
        of: find.byType(HomePage),
        matching: find.text('晨会：对齐本周排期'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(HomePage),
        matching: find.text('晚上跑步 3 公里'),
      ),
      findsOneWidget,
    );

    // 明天的计划不进「今天」
    expect(find.text('牙科复诊'), findsNothing);
    // 计时项不进首页列表
    expect(find.text('完成产品需求文档 v2'), findsNothing);
    expect(find.text('散步 20 分钟，放松一下'), findsNothing);
  });

  testWidgets('首页的「查看全部」跳到计划页', (WidgetTester tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('查看全部'));
    await tester.pumpAndSettle();

    expect(find.byType(PlansPage), findsOneWidget);
  });

  testWidgets('四象限默认只看今天，切到本周才包含明天的计划', (WidgetTester tester) async {
    await pumpApp(tester);

    await tester.tap(navItem('四象限'));
    await tester.pumpAndSettle();

    expect(find.byType(QuadrantsPage), findsOneWidget);
    expect(find.text('晨会：对齐本周排期'), findsOneWidget);
    expect(find.text('晚上跑步 3 公里'), findsOneWidget);
    // V1.1.2 起四象限有自己的范围，默认是「今天」，明天的事不进来
    expect(find.text('牙科复诊'), findsNothing);
    // 计时项不参与分类
    expect(find.text('完成产品需求文档 v2'), findsNothing);
    expect(find.text('整理本周复盘笔记'), findsNothing);

    // 切到「本周」之后，明天那条就出现了
    await tester.tap(find.text('本周'));
    await tester.pumpAndSettle();
    expect(find.text('牙科复诊'), findsOneWidget);
  });

  testWidgets('在四象限点一下计划就标成完成', (WidgetTester tester) async {
    await pumpApp(tester);

    await tester.tap(navItem('四象限'));
    await tester.pumpAndSettle();

    final Finder plan = find.text('晨会：对齐本周排期');
    await tester.tap(plan);
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(plan).style?.decoration,
      TextDecoration.lineThrough,
    );
    expect(find.text('已完成'), findsOneWidget);
  });
}
