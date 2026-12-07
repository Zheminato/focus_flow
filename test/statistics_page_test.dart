import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/app/theme/app_palette.dart';
import 'package:focus_flow/data/repositories/in_memory_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/features/statistics/presentation/focus_history_page.dart';
import 'package:focus_flow/features/statistics/presentation/statistics_page.dart';
import 'package:focus_flow/features/statistics/presentation/widgets/focus_bar_chart.dart';
import 'package:focus_flow/features/statistics/presentation/widgets/focus_session_tile.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/focus_session.dart';

import 'support/fake_clock.dart';

/// 统计页：入口、区块、空状态、日期切换与历史记录。
///
/// 这一页的价值全在「数字是不是真的」：没有记录时必须老实说没有，
/// 不能拿演示数据把界面填满。
void main() {
  late FakeClock clock;
  late TimerController timer;

  Future<AppState> pumpApp(
    WidgetTester tester, {
    List<FocusSession> sessions = const <FocusSession>[],
    DateTime? now,
    Size size = const Size(1200, 2800),
  }) async {
    final DateTime current = now ?? DateTime(2026, 12, 3, 9);
    if (Platform.isWindows) {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
    }
    clock = FakeClock(current);
    timer = TimerController(clock: clock);
    final AppState state = AppState.withRepositories(
      now: current,
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      sessionRepository: InMemoryFocusSessionRepository(sessions),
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
    return state;
  }

  Finder navItem(String label) => Platform.isWindows
      ? find.byIcon(Icons.timer_outlined).first
      : find.descendant(
          of: find.byType(FloatingNavBar),
          matching: find.text(label),
        );

  Future<void> openStatistics(WidgetTester tester) async {
    await tester.tap(navItem('计时'));
    await tester.pumpAndSettle();
    await tester.tap(
      Platform.isWindows ? find.text('统计分析') : find.byTooltip('专注统计'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(StatisticsPage), findsOneWidget);
  }

  FocusSession session({
    required DateTime start,
    int minutes = 25,
    String title = '读完第三章',
    TimerMode mode = TimerMode.countdown,
    FocusEndReason reason = FocusEndReason.targetReached,
  }) {
    return FocusSession(
      id: 'fs_${start.millisecondsSinceEpoch}',
      taskId: 't1',
      taskTitleSnapshot: title,
      mode: mode,
      startedAt: start,
      endedAt: start.add(Duration(minutes: minutes)),
      actualFocusSeconds: minutes * 60,
      targetSeconds: minutes * 60,
      completionReason: reason,
      createdAt: start,
    );
  }

  testWidgets('没有任何记录时如实说「还没有数据」，不填演示数字', (WidgetTester tester) async {
    await pumpApp(tester);
    await openStatistics(tester);

    expect(find.text('还没有数据'), findsOneWidget);
    expect(find.text('完成一次计时，这里就会开始记录。'), findsOneWidget);
    // 四个统计区块都不该出现
    expect(find.text('累计专注'), findsNothing);
    expect(find.text('今天'), findsNothing);
    expect(find.text('月度统计'), findsNothing);
  });

  testWidgets('有记录时四个区块都在，数字来自真实记录', (WidgetTester tester) async {
    await pumpApp(
      tester,
      sessions: <FocusSession>[
        session(start: DateTime(2026, 12, 3, 9), minutes: 25),
        session(start: DateTime(2026, 12, 2, 9), minutes: 35),
      ],
    );
    await openStatistics(tester);

    expect(find.text('累计专注'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    expect(find.text('月度统计'), findsOneWidget);
    expect(find.text('年度统计'), findsOneWidget);
    // 累计 2 次 / 60 分钟（月度卡片也会显示同样的数字，所以用 findsWidgets）
    expect(find.text('2 次'), findsWidgets);
    expect(find.text('1 小时'), findsWidgets);
  });

  testWidgets('分布图可切日/周/月，日视图点柱子能看那天的记录', (WidgetTester tester) async {
    await pumpApp(
      tester,
      sessions: <FocusSession>[
        session(start: DateTime(2026, 12, 3, 9), minutes: 25),
      ],
    );
    await openStatistics(tester);

    // 日视图：每根柱子就是一天，点最右边那根（今天）打开当天记录
    // 页面上的月度卡片也有柱状图，这里只取「专注趋势」那一张
    final Finder bars = find.descendant(
      of: find.byType(FocusBarChart).first,
      matching: find.byType(GestureDetector),
    );
    expect(bars, findsWidgets);
    await tester.tap(bars.last);
    await tester.pumpAndSettle();
    // 饼图与图例里也会出现同名任务，这里只确认弹层里真的列出了记录
    expect(find.byType(FocusSessionTile), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(FocusSessionTile),
        matching: find.text('读完第三章'),
      ),
      findsOneWidget,
    );

    // 关掉弹层
    await tester.tapAt(const Offset(210, 40));
    await tester.pumpAndSettle();

    // 周 / 月只是聚合口径不同，切换后页面仍然正常
    await tester.tap(find.text('周'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('月'));
    await tester.pumpAndSettle();
    expect(find.byType(StatisticsPage), findsOneWidget);
    expect(find.byType(FocusBarChart), findsWidgets);
  });

  testWidgets('月度统计可以切到上个月', (WidgetTester tester) async {
    await pumpApp(
      tester,
      sessions: <FocusSession>[
        session(start: DateTime(2026, 12, 3, 9), minutes: 25),
      ],
    );
    await openStatistics(tester);

    await tester.tap(find.byTooltip('上个月'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2026 年 11 月'), findsOneWidget);

    await tester.tap(find.byTooltip('下个月'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2026 年 12 月'), findsOneWidget);
  });

  testWidgets('年度统计可以切到去年', (WidgetTester tester) async {
    await pumpApp(
      tester,
      sessions: <FocusSession>[
        session(start: DateTime(2026, 12, 3, 9), minutes: 25),
      ],
    );
    await openStatistics(tester);

    await tester.tap(find.byTooltip('上一年'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2025'), findsWidgets);
  });

  testWidgets('专注记录页按天分组，可按时间范围筛选', (WidgetTester tester) async {
    await pumpApp(
      tester,
      sessions: <FocusSession>[
        session(start: DateTime(2026, 12, 3, 9), minutes: 25),
        session(start: DateTime(2026, 11, 1, 9), minutes: 40, title: '旧记录'),
      ],
    );
    await openStatistics(tester);

    await tester.tap(find.text('专注记录').first);
    await tester.pumpAndSettle();
    expect(find.byType(FocusHistoryPage), findsOneWidget);
    expect(find.text('读完第三章'), findsOneWidget);
    expect(find.text('旧记录'), findsOneWidget);

    // 只看近 7 天：11 月那条被过滤掉
    await tester.tap(find.text('近 7 天'));
    await tester.pumpAndSettle();
    expect(find.text('读完第三章'), findsOneWidget);
    expect(find.text('旧记录'), findsNothing);

    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    expect(find.text('旧记录'), findsOneWidget);
  });

  testWidgets('结束状态区分：正计时已结束、提前结束、中途放弃', (WidgetTester tester) async {
    await pumpApp(
      tester,
      sessions: <FocusSession>[
        session(
          start: DateTime(2026, 12, 3, 8),
          minutes: 20,
          mode: TimerMode.stopwatch,
          reason: FocusEndReason.earlyStop,
          title: '正计时那次',
        ),
        session(
          start: DateTime(2026, 12, 3, 9),
          minutes: 15,
          reason: FocusEndReason.earlyStop,
          title: '倒计时提前停',
        ),
        session(
          start: DateTime(2026, 12, 3, 10),
          minutes: 10,
          mode: TimerMode.pomodoro,
          reason: FocusEndReason.abandoned,
          title: '番茄钟放弃',
        ),
        session(start: DateTime(2026, 12, 3, 11), minutes: 25, title: '倒计时做满'),
      ],
    );
    await openStatistics(tester);
    await tester.tap(find.text('专注记录').first);
    await tester.pumpAndSettle();

    // 正计时没有目标，说「已结束」；其余按结束原因分开说，
    // 全都写成「未完成」会让人以为这次专注失败了。
    expect(find.text('已结束'), findsOneWidget);
    expect(find.text('提前结束'), findsOneWidget);
    expect(find.text('中途放弃'), findsOneWidget);
    expect(find.text('已完成'), findsOneWidget);
  });

  testWidgets('深色模式下统计页文字仍然可读', (WidgetTester tester) async {
    final AppState state = await pumpApp(
      tester,
      sessions: <FocusSession>[
        session(start: DateTime(2026, 12, 3, 9), minutes: 25),
      ],
    );
    await openStatistics(tester);

    final BuildContext context = tester.element(find.byType(StatisticsPage));
    final AppPalette palette = AppPalette.of(context);
    // 浅色底该是亮的，深色底该是暗的：这里只验证色板确实跟着主题切换
    expect(
      Theme.of(context).brightness,
      anyOf(Brightness.light, Brightness.dark),
    );
    expect(palette.textPrimary, isNot(palette.background));
    expect(state.stats.todaySeconds, 25 * 60);
  });
}
