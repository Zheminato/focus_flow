import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_editor_sheet.dart';
import 'package:focus_flow/features/tasks/presentation/widgets/task_editor_sheet.dart';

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
  testWidgets('添加计划流程', (WidgetTester tester) async {
    await pumpApp(tester);
    await tester.tap(navItem('计划'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('添加计划'));
    await tester.pumpAndSettle();
    expect(find.byType(PlanEditorSheet), findsOneWidget);

    // 计划页现在也有搜索框了，标题要按弹窗内部定位
    await tester.enterText(
      find
          .descendant(
            of: find.byType(PlanEditorSheet),
            matching: find.byType(TextField),
          )
          .first,
      '下午三点开会',
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(PlanEditorSheet),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PlanEditorSheet), findsNothing);
    expect(find.text('下午三点开会'), findsWidgets);
  });

  testWidgets('添加待办流程', (WidgetTester tester) async {
    await pumpApp(tester);
    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('新建计时项').last);
    await tester.pumpAndSettle();
    expect(find.byType(TaskEditorSheet), findsOneWidget);

    // 计时页现在多了搜索框，不能再用「第一个 TextField」定位标题
    await tester.enterText(
      find
          .descendant(
            of: find.byType(TaskEditorSheet),
            matching: find.byType(TextField),
          )
          .first,
      '背单词',
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(TaskEditorSheet),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(TaskEditorSheet), findsNothing);
    expect(find.text('背单词'), findsWidgets);
  });

  testWidgets('收集箱添加与删除', (WidgetTester tester) async {
    await pumpApp(tester);
    await tester.tap(navItem('收集箱'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '测试想法');
    await tester.pumpAndSettle();

    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();

    expect(find.text('测试想法'), findsOneWidget);
    expect(find.text('5 条'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('测试想法'), findsNothing);
    expect(find.text('已删除一条记录'), findsOneWidget);
  });

  testWidgets('收集箱整理成计划，整理完从收集箱移走', (WidgetTester tester) async {
    await pumpApp(tester);
    await tester.tap(navItem('收集箱'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '想学高数 45 分钟');
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(find.text('想学高数 45 分钟'), findsOneWidget);

    await tester.tap(find.text('转为计划').first);
    await tester.pumpAndSettle();

    // 弹出的是「添加计划」那个弹窗，只是「要做什么」已经填好
    expect(find.byType(PlanEditorSheet), findsOneWidget);
    final TextField titleField = tester.widget<TextField>(
      find
          .descendant(
            of: find.byType(PlanEditorSheet),
            matching: find.byType(TextField),
          )
          .first,
    );
    expect(titleField.controller?.text, '想学高数 45 分钟');

    await tester.tap(
      find.descendant(
        of: find.byType(PlanEditorSheet),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PlanEditorSheet), findsNothing);
    expect(find.text('想学高数 45 分钟'), findsNothing);
    expect(find.text('已转为计划。'), findsOneWidget);

    await tester.tap(navItem('计划'));
    await tester.pumpAndSettle();
    // V1.1.0 起计划页会同时把它画在日历格子里和下方列表里，标题出现多处
    expect(find.text('想学高数 45 分钟'), findsWidgets);
  });

  testWidgets('整理可以撤销：笔记回来，计划一起撤销', (WidgetTester tester) async {
    await pumpApp(tester);
    await tester.tap(navItem('收集箱'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '背一章单词');
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('转为计划').first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(PlanEditorSheet),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();

    expect(find.text('背一章单词'), findsOneWidget);
    await tester.tap(navItem('计划'));
    await tester.pumpAndSettle();
    expect(find.text('背一章单词'), findsNothing);
  });
}
