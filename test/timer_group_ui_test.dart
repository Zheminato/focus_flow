import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/tasks/presentation/timer_group_editor_page.dart';
import 'package:focus_flow/features/tasks/presentation/timer_groups_page.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';

import 'support/fake_clock.dart';

/// 计时集的界面流程：入口位置、新建、编辑、开始整组。
void main() {
  late FakeClock clock;
  late TimerController timer;
  late AppState state;

  Future<void> pumpApp(WidgetTester tester) async {
    if (Platform.isWindows) {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
    }
    clock = FakeClock(DateTime(2026, 12, 1, 9));
    timer = TimerController(clock: clock);
    state = AppState.demo(now: DateTime(2026, 12, 1, 9));
    addTearDown(timer.dispose);
    addTearDown(state.dispose);

    tester.view.physicalSize = Platform.isWindows
        ? const Size(1200, 1700)
        : const Size(420, 1700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      FocusFlowApp(timerController: timer, appState: state),
    );
    await tester.pumpAndSettle();
  }

  Finder navItem(String label) => Platform.isWindows
      ? find.byIcon(Icons.timer_outlined).first
      : find.descendant(
          of: find.byType(FloatingNavBar),
          matching: find.text(label),
        );

  Future<void> openGroups(WidgetTester tester) async {
    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.playlist_play_rounded));
    await tester.pumpAndSettle();
  }

  testWidgets('计时集入口在计时页右上角、新建按钮左边', (WidgetTester tester) async {
    await pumpApp(tester);
    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();

    if (!Platform.isWindows) {
      final Offset groupButton = tester.getCenter(
        find.byIcon(Icons.playlist_play_rounded),
      );
      final Offset addButton = tester.getCenter(
        find.byIcon(Icons.add_rounded).first,
      );
      expect(groupButton.dx, lessThan(addButton.dx));
    } else {
      expect(find.text('管理计时集'), findsOneWidget);
    }

    await tester.tap(find.byIcon(Icons.playlist_play_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(TimerGroupsPage), findsOneWidget);
    expect(find.text('计时集'), findsOneWidget);
    expect(find.text('上午两件事'), findsOneWidget);
    expect(find.text('读书加散步'), findsOneWidget);
  });

  testWidgets('可以新建一个计时集并挑两项加进去', (WidgetTester tester) async {
    await pumpApp(tester);
    await openGroups(tester);

    await tester.tap(find.text('新建计时集'));
    await tester.pumpAndSettle();
    expect(find.byType(TimerGroupEditorPage), findsOneWidget);

    await tester.enterText(find.byType(TextField), '晚间复习');
    await tester.tap(find.text('添加计时项'));
    await tester.pumpAndSettle();

    Future<void> pick(String title) async {
      await tester.tap(
        find.descendant(
          of: find.byType(CheckboxListTile),
          matching: find.text(title),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pick('完成产品需求文档 v2');
    await pick('回复客户邮件');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.byType(TimerGroupEditorPage), findsNothing);
    expect(find.text('晚间复习'), findsOneWidget);
    expect(state.timerGroups.first.title, '晚间复习');
    expect(state.tasksInGroup(state.timerGroups.first).length, 2);
  });

  testWidgets('编辑计时集可以改名并删掉一项', (WidgetTester tester) async {
    await pumpApp(tester);
    await openGroups(tester);

    await tester.tap(find.byIcon(Icons.edit_outlined).first);
    await tester.pumpAndSettle();
    expect(find.byType(TimerGroupEditorPage), findsOneWidget);

    // 已有计时集的名字默认只读，点一下才展开改名输入框
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('读书加散步').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '只留一件');
    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('只留一件'), findsOneWidget);
    expect(find.text('1 项'), findsOneWidget);
    final group = state.timerGroups.firstWhere((g) => g.title == '只留一件');
    expect(group.taskIds, hasLength(1));
  });

  testWidgets('开始整组后回到计时页并显示运行进度', (WidgetTester tester) async {
    await pumpApp(tester);
    await openGroups(tester);

    // 列表里新建的排最上面，所以第一张卡是「读书加散步」（t03 → t05）
    await tester.tap(find.text('连续开始').first);
    await tester.pumpAndSettle();

    expect(find.byType(TimerGroupsPage), findsNothing);
    expect(find.textContaining('第 1 / 2 项'), findsOneWidget);
    expect(find.textContaining('正在跑'), findsNothing);
    expect(timer.hasGroupRun, isTrue);
    expect(timer.groupRunPosition, 1);
    expect(timer.state.taskId, 't03');
  });
  testWidgets(
    'Windows: select a dated plan occurrence to start a linked group',
    (WidgetTester tester) async {
      await pumpApp(tester);
      final plan = state.createPlan(
        title: 'QA 计时集关联测试',
        at: DateTime(2026, 12, 2, 11),
      )!;
      await openGroups(tester);
      await tester.tap(find.text('关联计划开始').first);
      await tester.pumpAndSettle();
      expect(find.text(plan.title), findsNothing);
      await tester.tap(find.byTooltip('后一天'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('timer-link-' + plan.id)));
      await tester.pumpAndSettle();
      expect(find.byType(TimerGroupsPage), findsNothing);
      expect(timer.hasGroupRun, isTrue);
      expect(timer.state.planLink?.planId, plan.id);
      expect(timer.state.planLink?.titleSnapshot, plan.title);
    },
    skip: !Platform.isWindows,
  );
}
