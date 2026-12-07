import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/repositories/in_memory_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/features/home/presentation/widgets/focus_goal_sheet.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/focus_session.dart';

import 'support/fake_clock.dart';

/// 首页「今日专注」。
///
/// 这里守两条：卡片上的分钟数必须是今天真跑过的计时，不是演示数据；
/// 目标线可以自己改，改完立刻生效并记住。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  FocusSession session({int minutes = 45, DateTime? start}) {
    final DateTime at = start ?? DateTime(2026, 12, 3, 9);
    return FocusSession(
      id: 'fs_home',
      taskId: 't1',
      taskTitleSnapshot: '读完第三章',
      mode: TimerMode.countdown,
      startedAt: at,
      endedAt: at.add(Duration(minutes: minutes)),
      actualFocusSeconds: minutes * 60,
      targetSeconds: minutes * 60,
      completionReason: FocusEndReason.targetReached,
      createdAt: at,
    );
  }

  Future<AppState> pumpHome(
    WidgetTester tester, {
    List<FocusSession> sessions = const <FocusSession>[],
  }) async {
    final DateTime now = DateTime(2026, 12, 3, 20);
    final FakeClock clock = FakeClock(now);
    final TimerController timer = TimerController(clock: clock);
    final AppState state = AppState.withRepositories(
      now: now,
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      sessionRepository: InMemoryFocusSessionRepository(sessions),
    );
    addTearDown(timer.dispose);
    addTearDown(state.dispose);

    tester.view.physicalSize = const Size(420, 1700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      FocusFlowApp(timerController: timer, appState: state),
    );
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets('今日专注显示今天真正跑过的分钟数', (WidgetTester tester) async {
    await pumpHome(tester, sessions: <FocusSession>[session(minutes: 45)]);

    expect(find.text('今日专注'), findsOneWidget);
    expect(find.text('45 分钟'), findsOneWidget);
    expect(find.text('再专注 1 小时 15 分 就能达成今日目标'), findsOneWidget);
  });

  testWidgets('昨天的记录不算进今天', (WidgetTester tester) async {
    await pumpHome(
      tester,
      sessions: <FocusSession>[session(minutes: 45, start: DateTime(2026, 12, 2, 9))],
    );

    expect(find.text('45 分钟'), findsNothing);
    expect(find.text('0 分钟'), findsOneWidget);
  });

  testWidgets('点目标标签可以改目标，改完立刻生效', (WidgetTester tester) async {
    final AppState state = await pumpHome(
      tester,
      sessions: <FocusSession>[session(minutes: 45)],
    );

    expect(state.focusGoalMinutes, AppState.defaultFocusGoalMinutes);
    expect(find.text('目标 2 小时'), findsOneWidget);

    await tester.tap(find.text('目标 2 小时'));
    await tester.pumpAndSettle();
    expect(find.byType(FocusGoalSheet), findsOneWidget);

    await tester.tap(find.descendant(
      of: find.byType(FocusGoalSheet),
      matching: find.text('1 小时'),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(state.focusGoalMinutes, 60);
    expect(find.text('目标 1 小时'), findsOneWidget);
    expect(find.text('目标已更新'), findsOneWidget);
  });

  test('目标值被夹在合法区间内，并会存下来', () async {
    final AppState state = AppState.withRepositories(
      now: DateTime(2026, 12, 3),
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      sessionRepository: InMemoryFocusSessionRepository(),
    );
    addTearDown(state.dispose);

    state.setFocusGoalMinutes(5);
    expect(state.focusGoalMinutes, AppState.minFocusGoalMinutes);

    state.setFocusGoalMinutes(9999);
    expect(state.focusGoalMinutes, AppState.maxFocusGoalMinutes);

    state.setFocusGoalMinutes(90);
    await pumpEventQueue();

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(AppState.focusGoalPrefsKey), 90);

    // 下次启动读回来
    final AppState reloaded = AppState.withRepositories(
      now: DateTime(2026, 12, 3),
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      sessionRepository: InMemoryFocusSessionRepository(),
    );
    addTearDown(reloaded.dispose);
    await reloaded.loadFocusGoal();
    expect(reloaded.focusGoalMinutes, 90);
  });

  test('存的目标越界时忽略，回到默认值', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      AppState.focusGoalPrefsKey: 10,
    });
    final AppState state = AppState.withRepositories(
      now: DateTime(2026, 12, 3),
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      sessionRepository: InMemoryFocusSessionRepository(),
    );
    addTearDown(state.dispose);
    await state.loadFocusGoal();

    expect(state.focusGoalMinutes, AppState.defaultFocusGoalMinutes);
  });
}
