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

/// 全屏专注页的版面适配。
///
/// 页面的定位方式是「最小高度 + spaceBetween」，所以真正的风险不是溢出，
/// 而是某个屏幕下手感不对：时间被挤到边上、主按钮跑到屏幕外、字号放大后
/// 元素互相压住。这里用几种真实存在的屏幕尺寸把它们钉住：
/// 320×568（老旧小屏）、360×640（矮屏）、412×915（常见大屏），
/// 以及 360×640 + 1.3 倍系统字体。
void main() {
  late FakeClock clock;
  late TimerController timer;
  late AppState state;

  Future<void> pumpApp(
    WidgetTester tester, {
    required Size size,
    double textScale = 1.0,
  }) async {
    clock = FakeClock();
    timer = TimerController(clock: clock);
    state = AppState.demo(now: DateTime(2026, 12, 1, 9));
    addTearDown(timer.dispose);
    addTearDown(state.dispose);

    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      FocusFlowApp(timerController: timer, appState: state),
    );
    await tester.pumpAndSettle();
  }

  Finder navItem(String label) => find.descendant(
    of: find.byType(FloatingNavBar),
    matching: find.text(label),
  );

  Future<void> openFocusPage(WidgetTester tester) async {
    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();
    expect(find.byType(TimerMiniBar), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(TimerMiniBar),
        matching: find.byIcon(Icons.fullscreen_rounded),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FocusTimerPage), findsOneWidget);
  }

  for (final Size size in <Size>[
    const Size(320, 568),
    const Size(360, 640),
    const Size(412, 915),
  ]) {
    testWidgets('${size.width.toInt()}×${size.height.toInt()} 上时间居中且不被裁切', (
      WidgetTester tester,
    ) async {
      await pumpApp(tester, size: size);
      await openFocusPage(tester);

      final Offset clockCenter = tester.getCenter(find.text('00:00'));
      expect(clockCenter.dx, closeTo(size.width / 2, 2), reason: '时间必须水平居中');
      expect(
        clockCenter.dy,
        inInclusiveRange(size.height * 0.38, size.height * 0.62),
        reason: '时间应落在垂直中间一带',
      );

      // 主按钮完整落在屏幕内，不被底部裁掉
      final Rect button = tester.getRect(
        find.widgetWithText(FilledButton, '开始专注'),
      );
      expect(button.bottom, lessThanOrEqualTo(size.height));
      expect(button.width, greaterThan(size.width * 0.7));
    });
  }

  testWidgets('系统字体放大到 1.3 倍时不溢出、时间仍是视觉中心', (WidgetTester tester) async {
    await pumpApp(tester, size: const Size(360, 640), textScale: 1.3);
    await openFocusPage(tester);

    expect(tester.takeException(), isNull);
    final Offset clockCenter = tester.getCenter(find.text('00:00'));
    expect(clockCenter.dx, closeTo(180, 2));
    // 按钮和当前任务都在屏幕内
    expect(
      tester.getRect(find.widgetWithText(FilledButton, '开始专注')).bottom,
      lessThanOrEqualTo(640),
    );
    expect(
      tester.getRect(find.textContaining('接下来 ·')).bottom,
      lessThanOrEqualTo(640),
    );
  });

  testWidgets('三种模式各自只显示该显示的东西', (WidgetTester tester) async {
    await pumpApp(tester, size: const Size(412, 915));
    await openFocusPage(tester);

    // 正计时：不解释「记录实际投入的时间」，也没有时长胶囊
    expect(find.text('正计时'), findsOneWidget);
    expect(find.text('记录实际投入的时间'), findsNothing);
    expect(find.text('15 分钟'), findsNothing);

    // 倒计时：准备阶段显示时长胶囊与目标时长说明
    await tester.tap(find.text('倒计时'));
    await tester.pumpAndSettle();
    expect(find.text('25:00'), findsOneWidget);
    expect(find.text('15 分钟'), findsOneWidget);
    expect(find.text('25 分钟专注'), findsOneWidget);

    // 开了计时之后时长胶囊收起，运行中不能再改参数
    await tester.tap(find.text('开始专注'));
    await tester.pump();
    expect(find.text('15 分钟'), findsNothing);
    expect(find.text('暂停'), findsOneWidget);
    expect(find.text('结束本次'), findsOneWidget);
  });

  testWidgets('番茄钟休息阶段的状态写「休息中」，而不是「专注中」', (WidgetTester tester) async {
    await pumpApp(tester, size: const Size(412, 915));
    await openFocusPage(tester);

    await tester.tap(find.text('番茄钟'));
    await tester.pumpAndSettle();
    expect(find.text('准备开始'), findsOneWidget);
    expect(find.text('专注阶段 · 25 分钟'), findsOneWidget);

    await tester.tap(find.text('开始专注'));
    await tester.pump();
    expect(find.text('专注中'), findsOneWidget);

    clock.advance(const Duration(minutes: 25));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('本轮已完成'), findsOneWidget);

    await tester.tap(find.text('开始休息'));
    await tester.pump();
    expect(find.text('休息中'), findsOneWidget);
    expect(find.text('专注中'), findsNothing);
    // 休息阶段不提供「结束本次」，退出走顶部的重置
    expect(find.text('结束本次'), findsNothing);
    expect(find.byTooltip('重置计时'), findsOneWidget);
  });

  testWidgets('计时集在跑时顶部显示进度，当前任务仍然突出', (WidgetTester tester) async {
    await pumpApp(tester, size: const Size(412, 915));
    await openFocusPage(tester);

    final List<TaskItem> tasks = state.tasks
        .where((TaskItem t) => !t.isDone)
        .toList();
    expect(
      timer.startGroup(id: 'g1', title: '晨间流程', tasks: tasks.take(2).toList()),
      isTrue,
    );
    await tester.pumpAndSettle();

    expect(find.text('「晨间流程」· 第 1 / 2 项'), findsOneWidget);
    expect(find.text('退出'), findsOneWidget);
    expect(find.textContaining('正在专注 · ${tasks.first.title}'), findsOneWidget);

    // 退出计时集之后进度条消失，计时本身继续
    await tester.tap(find.text('退出'));
    await tester.pumpAndSettle();
    expect(find.text('「晨间流程」· 第 1 / 2 项'), findsNothing);
    expect(find.text('暂停'), findsOneWidget);
  });
}
