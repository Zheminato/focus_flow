import 'package:flutter_test/flutter_test.dart';

import 'package:focus_flow/data/repositories/in_memory_focus_session_repository.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/data/timer_state_store.dart';
import 'package:focus_flow/features/timer/domain/pomodoro_phase.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/features/timer/domain/timer_session_result.dart';
import 'package:focus_flow/features/timer/domain/timer_status.dart';
import 'package:focus_flow/shared/models/focus_session.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:focus_flow/shared/models/task_timer_config.dart';

import 'support/fake_clock.dart';

/// 专注历史的「口径」测试。
///
/// 统计页上的每一个数字都来自这里产出的记录，所以这一层必须先把三种模式
/// 的结算规则钉死：只算真正在专注的时间、休息不算、放弃也算但不计为完成、
/// 同一段专注重复结算不会变成两条。
void main() {
  late FakeClock clock;
  late InMemoryTimerStateStore store;
  late List<TimerSessionResult> results;
  late TimerController controller;

  setUp(() {
    clock = FakeClock();
    store = InMemoryTimerStateStore();
    results = <TimerSessionResult>[];
    controller = TimerController(
      clock: clock,
      store: store,
      onSessionFinished: results.add,
    );
  });

  tearDown(() => controller.dispose());

  /// 推进假时钟，并按「回到前台」的方式让控制器重新对时
  void tick(Duration duration) {
    clock.advance(duration);
    controller.sync();
  }

  TaskItem task(String id, String title, TaskTimerConfig config) {
    return TaskItem(
      id: id,
      title: title,
      createdAt: DateTime(2026, 12, 1),
      quadrant: Quadrant.importantNotUrgent,
      tag: '学习',
      isDone: false,
      timerConfig: config,
    );
  }

  group('正计时', () {
    test('结束本次按真实累计时长记一条，目标为 0', () async {
      controller.attachTask('t1', '读完第三章');
      controller.start();
      tick(const Duration(minutes: 12));
      controller.finish();

      expect(results.length, 1);
      final TimerSessionResult result = results.single;
      expect(result.mode, TimerMode.stopwatch);
      expect(result.seconds, 12 * 60);
      expect(result.targetSeconds, 0);
      expect(result.reason, FocusEndReason.earlyStop);
      expect(result.taskTitle, '读完第三章');
      expect(result.startedAt, DateTime(2026, 12, 1, 9));
    });

    test('暂停的时间不计入专注时长', () async {
      controller.start();
      tick(const Duration(seconds: 40));
      controller.pause();
      tick(const Duration(minutes: 5));
      controller.resume();
      tick(const Duration(seconds: 30));
      controller.finish();

      expect(results.single.seconds, 70, reason: '暂停的 5 分钟不算专注');
    });

    test('不到 1 分钟的误触不写入历史', () async {
      controller.start();
      tick(const Duration(seconds: 30));
      controller.finish();

      expect(results, isEmpty);
    });
  });

  group('倒计时', () {
    test('到点结算一次，记为目标时长', () async {
      controller.setCountdownMinutes(25);
      controller.selectMode(TimerMode.countdown);
      controller.start();
      tick(const Duration(minutes: 25));
      tick(const Duration(seconds: 5));

      expect(results.length, 1);
      expect(results.single.seconds, 25 * 60);
      expect(results.single.targetSeconds, 25 * 60);
      expect(results.single.reason, FocusEndReason.targetReached);
    });

    test('提前结束按实际投入记，不按目标时长记', () async {
      controller.setCountdownMinutes(25);
      controller.selectMode(TimerMode.countdown);
      controller.start();
      tick(const Duration(minutes: 8));
      controller.finish();

      expect(results.single.seconds, 8 * 60);
      expect(results.single.targetSeconds, 25 * 60);
      expect(results.single.reason, FocusEndReason.earlyStop);
    });

    test('到点后再 tick 也不会重复结算', () async {
      controller.setCountdownMinutes(15);
      controller.selectMode(TimerMode.countdown);
      controller.start();
      tick(const Duration(minutes: 15));
      tick(const Duration(minutes: 1));
      tick(const Duration(minutes: 1));

      expect(results.length, 1);
    });
  });

  group('番茄钟', () {
    test('只统计工作阶段，休息不产生记录', () async {
      controller.selectMode(TimerMode.pomodoro);
      controller.start();
      tick(const Duration(minutes: 25));
      expect(results.length, 1);
      expect(results.single.phase, PomodoroPhase.work);
      expect(results.single.seconds, 25 * 60);

      controller.startBreak();
      tick(const Duration(minutes: 5));
      expect(results.length, 1, reason: '休息也是一段时间，但不是专注');

      controller.startNextRound();
      controller.start();
      tick(const Duration(minutes: 25));
      expect(results.length, 2, reason: '第二轮工作阶段单独记一条');
      expect(results.last.reason, FocusEndReason.targetReached);
    });

    test('工作阶段中途重置：记录已投入的时间，但不算完成', () async {
      controller.selectMode(TimerMode.pomodoro);
      controller.start();
      tick(const Duration(minutes: 7));
      controller.reset();

      expect(results.length, 1);
      expect(results.single.seconds, 7 * 60);
      expect(results.single.reason, FocusEndReason.abandoned);
      expect(results.single.targetSeconds, 25 * 60);
    });

    test('休息阶段重置不记录（那本来就不是专注）', () async {
      controller.selectMode(TimerMode.pomodoro);
      controller.start();
      tick(const Duration(minutes: 25));
      controller.startBreak();
      tick(const Duration(minutes: 2));
      controller.reset();

      expect(results.length, 1, reason: '只有前面那次工作阶段');
    });
  });

  group('计时集', () {
    test('每一项各记一条，时长不会被写成整组总和', () async {
      final List<TaskItem> tasks = <TaskItem>[
        task('t1', '第一项',
            const TaskTimerConfig(mode: TimerMode.countdown, countdownMinutes: 15)),
        task('t2', '第二项',
            const TaskTimerConfig(mode: TimerMode.countdown, countdownMinutes: 15)),
      ];
      expect(controller.startGroup(id: 'g1', title: '晨间流程', tasks: tasks),
          isTrue);
      expect(controller.groupRunPosition, 1);

      tick(const Duration(minutes: 15));
      expect(results.length, 1);
      expect(results.single.taskTitle, '第一项');
      expect(results.single.seconds, 15 * 60);
      expect(results.single.groupId, 'g1');

      // 第一项跑完会自动接上第二项并开始计时
      expect(controller.groupRunPosition, 2);
      expect(controller.state.taskTitle, '第二项');

      tick(const Duration(minutes: 15));
      expect(results.length, 2);
      expect(results.last.taskTitle, '第二项');
      expect(results.last.seconds, 15 * 60, reason: '不是 30 分钟');
      expect(controller.hasGroupRun, isFalse, reason: '整组跑完自动收起');
    });

    test('恢复时补推进到下一项，但不会自己开跑', () async {
      // 复现「上一项结算已落盘、接下一项还没落盘」就杀进程的时刻
      final TaskItem first = task(
        't1',
        '第一项',
        const TaskTimerConfig(mode: TimerMode.countdown, countdownMinutes: 15),
      );
      final TaskItem second = task(
        't2',
        '第二项',
        const TaskTimerConfig(mode: TimerMode.countdown, countdownMinutes: 15),
      );
      await store.write(<String, Object?>{
        'mode': 'countdown',
        'status': 'finished',
        'phase': 'work',
        'target': 900,
        'accumulated': 900,
        'startedAt': null,
        'rounds': 1,
        'handled': true,
        'result': 900,
        'taskId': 't1',
        'taskTitle': '第一项',
        'sessionStart': DateTime(2026, 12, 1, 9).millisecondsSinceEpoch,
        TimerController.groupRunKey: <String, Object?>{
          'id': 'g1',
          'title': '晨间流程',
          'index': 0,
          'tasks': <Object?>[first.toJson(), second.toJson()],
        },
      });

      final TimerController restored = TimerController(
        clock: clock,
        store: store,
        onSessionFinished: results.add,
      );
      addTearDown(restored.dispose);
      await restored.restore();

      expect(results.length, 1, reason: '上一项如实补记');
      expect(restored.groupRunPosition, 2, reason: '推进到第 2 项');
      expect(restored.state.taskTitle, '第二项');
      expect(
        restored.status,
        isNot(TimerStatus.running),
        reason: '恢复出来的下一项不能自己跑起来',
      );

      // 用户没按开始，过半小时也不该多出记录
      clock.advance(const Duration(minutes: 30));
      restored.sync();
      expect(results.length, 1, reason: '没人看着就不该凭空攒专注时长');
    });

    test('退出计时集后不再自动接下一项', () async {
      final List<TaskItem> tasks = <TaskItem>[
        task('t1', '第一项',
            const TaskTimerConfig(mode: TimerMode.countdown, countdownMinutes: 15)),
        task('t2', '第二项',
            const TaskTimerConfig(mode: TimerMode.countdown, countdownMinutes: 15)),
      ];
      controller.startGroup(id: 'g1', title: '晨间流程', tasks: tasks);
      controller.stopGroup();
      expect(controller.hasGroupRun, isFalse);

      tick(const Duration(minutes: 15));
      expect(results.length, 1);
      expect(controller.state.taskTitle, '第一项');
    });
  });

  group('幂等', () {
    test('进程被杀后恢复补记，记录 id 与原来一致，不会多出一条', () async {
      controller.setCountdownMinutes(15);
      controller.selectMode(TimerMode.countdown);
      controller.attachTask('t1', '读完第三章');
      controller.start();
      await controller.flush();

      // 后台放满 15 分钟：这期间没有任何界面在跑
      clock.advance(const Duration(minutes: 15));

      // 进程重启：同一份存储、同一个时钟
      final TimerController restored = TimerController(
        clock: clock,
        store: store,
        onSessionFinished: results.add,
      );
      addTearDown(restored.dispose);
      await restored.restore();

      expect(results.length, 1, reason: '恢复时补记一次');
      final TimerSessionResult first = results.single;

      // 再重启一次：状态已经是 finished，不应再补出第二条
      final List<TimerSessionResult> second = <TimerSessionResult>[];
      final TimerController again = TimerController(
        clock: clock,
        store: store,
        onSessionFinished: second.add,
      );
      addTearDown(again.dispose);
      await again.restore();

      // 就算补发了，确定性 id 相同，落库仍然只有一条
      final InMemoryFocusSessionRepository repository =
          InMemoryFocusSessionRepository();
      for (final TimerSessionResult result in <TimerSessionResult>[
        first,
        ...second,
      ]) {
        repository.insert(FocusSession(
          id: FocusSession.buildId(
            taskId: result.taskId,
            sessionStartedAt: result.startedAt!,
            mode: result.mode,
          ),
          taskId: result.taskId,
          taskTitleSnapshot: result.taskTitle ?? '专注',
          mode: result.mode,
          startedAt: result.startedAt!,
          endedAt: result.startedAt!.add(Duration(seconds: result.seconds)),
          actualFocusSeconds: result.seconds,
          targetSeconds: result.targetSeconds,
          completionReason: result.reason,
          createdAt: result.startedAt!,
        ));
      }
      expect(repository.readAll().length, 1);
      expect(repository.readAll().single.actualFocusSeconds, 15 * 60);
    });

    test('V0.4.0 遗留状态没有 sessionStart，重启多次也只记一条', () async {
      // V0.4.0 落盘的活动计时没有 sessionStart 字段：如果补记时靠「现在倒推」
      // 生成 id，每次启动都会算出一个新 id，同一次专注会被重复记账。
      await store.write(<String, Object?>{
        'mode': 'countdown',
        'status': 'finished',
        'phase': 'work',
        'target': 1500,
        'accumulated': 1500,
        'startedAt': null,
        'rounds': 1,
        'handled': true,
        'result': 1500,
        'taskId': 't1',
        'taskTitle': '读书加散步',
      });

      final InMemoryFocusSessionRepository repository =
          InMemoryFocusSessionRepository();
      void persist(TimerSessionResult result) {
        repository.insert(FocusSession(
          id: FocusSession.buildId(
            taskId: result.taskId,
            sessionStartedAt: result.startedAt!,
            mode: result.mode,
          ),
          taskId: result.taskId,
          taskTitleSnapshot: result.taskTitle ?? '专注',
          mode: result.mode,
          startedAt: result.startedAt!,
          endedAt: result.startedAt!.add(Duration(seconds: result.seconds)),
          actualFocusSeconds: result.seconds,
          targetSeconds: result.targetSeconds,
          completionReason: result.reason,
          createdAt: result.startedAt!,
        ));
      }

      final TimerController first = TimerController(
        clock: clock,
        store: store,
        onSessionFinished: persist,
      );
      addTearDown(first.dispose);
      await first.restore();
      await first.flush();
      expect(repository.readAll().length, 1, reason: '第一次恢复补记一条');

      // 隔一段时间再启动两次：起点已经随状态落盘，id 不会再变
      for (int i = 0; i < 2; i++) {
        clock.advance(const Duration(minutes: 7));
        final TimerController again = TimerController(
          clock: clock,
          store: store,
          onSessionFinished: persist,
        );
        addTearDown(again.dispose);
        await again.restore();
        await again.flush();
      }

      expect(
        repository.readAll().length,
        1,
        reason: '重启不应该把同一次专注重复写进历史',
      );
      expect(repository.readAll().single.actualFocusSeconds, 25 * 60);
    });
  });
}
