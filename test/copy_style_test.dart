import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/copy/app_copy_style.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/app/copy/lazy_copy.dart';
import 'package:focus_flow/app/copy/minimal_copy.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/shared/models/quadrant.dart';

/// 启动应用并进入首页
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

/// 从首页进入设置页
Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.settings_outlined));
  await tester.pumpAndSettle();
}

/// 在设置页选择「摆烂文学」
Future<void> chooseLazy(WidgetTester tester) async {
  await tester.tap(find.text('摆烂文学'));
  await tester.pumpAndSettle();
}

/// 从设置页返回首页，并等待操作提示自动消失
Future<void> backToHome(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.arrow_back_rounded));
  await tester.pumpAndSettle();
  // 提示条会短暂浮在页面之上，等它消失再继续操作
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('文案风格模型', () {
    test('默认使用简约理性，且保留 V0.1.0 原始文案', () {
      const MinimalCopy copy = MinimalCopy();
      expect(copy.style, AppCopyStyle.minimal);
      expect(copy.homeTaskSectionTitle, '今日计划');
      expect(copy.timerStart, '开始专注');
      expect(copy.inboxTitle, '收集箱');
      expect(copy.plansTitle, '计划');
      expect(copy.statsTitle, '统计');
      expect(copy.quadrantsTitle, '四象限');
      expect(copy.brandIntroSecondary, '没有账号，没有云端，没有推送。所有数据只保存在这台设备上。');
    });

    test('摆烂风格保留功能含义，并给出四象限别名', () {
      const LazyCopy copy = LazyCopy();
      expect(copy.inboxTitle, '脑子漏水收集处');
      expect(copy.timerStart, '开始专注');
      expect(copy.quadrantName(Quadrant.urgentImportant), '天塌了');
      expect(copy.quadrantName(Quadrant.importantNotUrgent), '下次一定');
      expect(copy.quadrantName(Quadrant.urgentNotImportant), '别人让我干的');
      expect(copy.quadrantName(Quadrant.notUrgentNotImportant), '摸鱼区');
    });

    test('关键错误提示不参与风格化，两套文案保持一致', () {
      expect(const LazyCopy().errorStorageUnavailable, contains('本地存储不可用'));
      expect(
        const LazyCopy().errorStorageUnavailable,
        const MinimalCopy().errorStorageUnavailable,
      );
    });

    test('读取本地保存的风格', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        CopyController.prefsKey: 'lazy',
      });
      final CopyController controller = CopyController();
      await controller.load();
      expect(controller.style, AppCopyStyle.lazy);
      expect(controller.copy, isA<LazyCopy>());
    });

    test('非法存储值回退到简约理性', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        CopyController.prefsKey: 'unknown-style',
      });
      final CopyController controller = CopyController();
      await controller.load();
      expect(controller.style, AppCopyStyle.minimal);
      expect(controller.copy, isA<MinimalCopy>());
    });

    test('切换风格写入本地存储', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final CopyController controller = CopyController();
      final bool saved = await controller.setStyle(AppCopyStyle.lazy);

      expect(saved, isTrue);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(CopyController.prefsKey), 'lazy');
    });
  });

  group('风格切换的界面表现', () {
    testWidgets('默认首页为简约理性文案', (WidgetTester tester) async {
      await pumpApp(tester);

      expect(find.text('今日计划'), findsOneWidget);
      expect(find.text('今日完成情况'), findsOneWidget);
    });

    testWidgets('设置页切换后，五个页面文案立即更新', (WidgetTester tester) async {
      await pumpApp(tester);
      await openSettings(tester);

      expect(find.text('表达风格'), findsOneWidget);
      expect(find.text('简约理性'), findsOneWidget);
      expect(find.text('摆烂文学'), findsOneWidget);

      await chooseLazy(tester);
      expect(find.text('摆烂文学'), findsOneWidget);

      await backToHome(tester);
      // 设置页返回后首页文案已切换
      expect(find.text('今天这几件安排'), findsOneWidget);
      expect(find.text('今天的进度'), findsOneWidget);

      await tester.tap(navItem('计划'));
      await tester.pumpAndSettle();
      expect(find.text('先把事放这儿，什么时候做另说'), findsOneWidget);
      expect(find.text('记一件事'), findsWidgets);

      await tester.tap(navItem('四象限'));
      await tester.pumpAndSettle();
      expect(find.text('天塌了'), findsOneWidget);
      expect(find.text('下次一定'), findsOneWidget);
      expect(find.text('别人让我干的'), findsOneWidget);
      expect(find.text('摸鱼区'), findsOneWidget);

      await tester.tap(navItem('收集箱'));
      await tester.pumpAndSettle();
      expect(find.text('脑子漏水收集处'), findsOneWidget);
      expect(find.text('不用整理，写下来就行'), findsOneWidget);

      // 摆烂风格下底栏这一项叫「开干」
      await tester.tap(navItem('开干'));
      await tester.pumpAndSettle();
      expect(find.text('想专注哪个就点哪个，用多少遍都行。'), findsOneWidget);

      // 统计不在底栏，也不在首页：入口在计时页右上角
      await tester.tap(find.byIcon(Icons.insights_rounded));
      await tester.pumpAndSettle();
      expect(find.text('这里记录的是实际发生的专注时间'), findsOneWidget);
      expect(find.text('一共练了多久'), findsOneWidget);
    });

    testWidgets('切换风格不影响主题与待办数量', (WidgetTester tester) async {
      await pumpApp(tester);

      final Brightness before =
          Theme.of(tester.element(find.byType(FloatingNavBar))).brightness;

      await openSettings(tester);
      await chooseLazy(tester);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();

      final Brightness after =
          Theme.of(tester.element(find.byType(FloatingNavBar))).brightness;
      expect(after, before);
      // 演示数据今日计划 2 条、已完成 0 条，切换文案不应改变这个数字
      expect(find.text('0/2'), findsOneWidget);
    });

    testWidgets('切回简约理性后文案恢复原样', (WidgetTester tester) async {
      await pumpApp(tester);
      await openSettings(tester);

      await chooseLazy(tester);
      await tester.tap(find.text('简约理性'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();

      expect(find.text('今日计划'), findsOneWidget);
      expect(find.text('今日完成情况'), findsOneWidget);
    });

    testWidgets('关于页只保留版本与数据说明，不做品牌宣传', (WidgetTester tester) async {
      await pumpApp(tester);
      await openSettings(tester);

      // V0.6.0 的设置页多了「数据管理」与「帮助」两段，关于入口被推到了
      // 首屏之外：先滚到它出现，再往前多带一点，确保它整个落进可视区。
      await tester.scrollUntilVisible(
        find.text('关于 FocusFlow'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.drag(
        find.byType(Scrollable).first,
        const Offset(0, -180),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('关于 FocusFlow'));
      await tester.pumpAndSettle();

      // 应用名跟随当前风格：默认是简约理性，就叫「坐看云起时」，
      // 与桌面图标下显示的名字一致。
      expect(find.text('坐看云起时'), findsOneWidget);
      expect(find.text('专注不了一点'), findsNothing);
      expect(find.text('v1.0.0+8'), findsOneWidget);
      // 数据说明与代码行为一致
      expect(find.text('所有数据保存在这台设备上。'), findsOneWidget);
      expect(find.text('不需要注册账号。'), findsOneWidget);
      // 品牌宣传已经全部移除
      expect(find.textContaining('待办还是得记'), findsNothing);
      expect(find.textContaining('极简的本地时间管理应用'), findsNothing);
    });
  });
}
