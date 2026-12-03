import 'package:flutter_test/flutter_test.dart';

import 'package:focus_flow/app/copy/minimal_copy.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/application/timer_surface_sync.dart';
import 'package:focus_flow/features/timer/data/timer_surface_channel.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/features/timer/domain/timer_status.dart';

import 'support/fake_clock.dart';

class _RecordingChannel extends TimerSurfaceChannel {
  final List<Map<String, Object?>?> notificationPushes =
      <Map<String, Object?>?>[];
  final List<String> events = <String>[];
  int timerEndCancellations = 0;
  int timerEndDismissals = 0;
  final List<Map<String, Object?>> timerEndNotices = <Map<String, Object?>>[];
  void Function(Map<String, Object?> data)? onTimerEnded;

  @override
  Future<void> pushWidget(Map<String, Object?> state) async {}

  @override
  Future<void> pushNotification(Map<String, Object?>? state) async {
    notificationPushes.add(state);
    events.add(state == null ? 'clear-notification' : 'show-notification');
  }

  @override
  void listen({
    required void Function(String action) onAction,
    void Function(bool granted)? onPermissionResult,
    void Function(Map<String, Object?> data)? onTimerEnded,
    void Function(Map<String, Object?> data)? onPlanReminder,
  }) {
    this.onTimerEnded = onTimerEnded;
  }

  @override
  Future<bool> nativeAvailable() async => false;

  @override
  Future<String?> consumePendingAction() async => null;

  @override
  Future<void> cancelTimerEnd() async {
    timerEndCancellations++;
    events.add('cancel-alarm');
  }

  @override
  Future<void> dismissTimerEndNotification() async {
    timerEndDismissals++;
    events.add('dismiss-timer-end-notice');
  }

  @override
  Future<void> showTimerEnd({
    required String title,
    required String text,
    required String bigText,
  }) async {
    timerEndNotices.add(<String, Object?>{
      'title': title,
      'text': text,
      'bigText': bigText,
    });
    events.add('show-timer-end');
  }

  void emitTimerEnded() {
    onTimerEnded?.call(<String, Object?>{
      'title': '倒计时',
      'text': '倒计时结束',
      'bigText': '倒计时结束',
    });
  }
}

void main() {
  late FakeClock clock;
  late TimerController controller;
  late _RecordingChannel channel;
  late TimerSurfaceSync sync;

  setUp(() {
    clock = FakeClock(DateTime(2026, 12, 4, 10));
    controller = TimerController(clock: clock);
    channel = _RecordingChannel();
    sync = TimerSurfaceSync(
      controller: controller,
      copyOf: MinimalCopy.new,
      todayMinutesOf: () => 0,
      goalMinutesOf: () => 120,
      plansOf: () => <PlanEntry>[],
      isDark: () => false,
      channel: channel,
    );
    controller.selectMode(TimerMode.countdown);
    controller.setCountdownMinutes(1);
    controller.start();
    sync.start();
  });

  tearDown(() {
    sync.stop();
    controller.dispose();
  });

  test('原生结束事件先校准完成态，再撤掉常驻计时通知', () {
    expect(controller.status, TimerStatus.running);
    expect(channel.notificationPushes.last, isNotNull);
    channel.timerEndCancellations = 0;
    channel.timerEndDismissals = 0;

    clock.advance(const Duration(seconds: 61));
    channel.emitTimerEnded();

    expect(controller.status, TimerStatus.finished);
    expect(controller.displaySeconds, 60);
    expect(channel.notificationPushes.last, isNull);
    // 只撤掉「已排的闹钟」，绝不能顺手撤掉刚发出去的完成通知
    expect(channel.timerEndCancellations, greaterThan(0));
    expect(
      channel.timerEndDismissals,
      0,
      reason: '到点后状态同步不能清掉通知栏里的完成通知，否则用户只剩震动',
    );
    expect(channel.events, contains('clear-notification'));
  });

  test('过早到达的结束事件不会误结束仍在运行的计时', () {
    clock.advance(const Duration(seconds: 20));
    channel.emitTimerEnded();

    expect(controller.status, TimerStatus.running);
    expect(controller.displaySeconds, 40);
    expect(channel.notificationPushes.last, isNotNull);
  });

  test('Dart 自然到点时补发完成通知，并撤掉常驻计时通知', () {
    channel.timerEndDismissals = 0;
    // 模拟到点后的时间校正（ticker / 回前台 / 原生事件都会走这条路）
    clock.advance(const Duration(seconds: 61));
    controller.sync();

    expect(controller.status, TimerStatus.finished);
    // 常驻通知已撤掉
    expect(channel.notificationPushes.last, isNull);
    expect(channel.events, contains('clear-notification'));
    // 完成通知已补发，且不会被同一轮状态同步清掉
    expect(channel.timerEndNotices, hasLength(1));
    expect(channel.timerEndNotices.first['text'], isNotEmpty);
    expect(channel.events, contains('show-timer-end'));
    expect(channel.timerEndDismissals, 0);
  });

  test('开始新一轮计时才清掉上一轮留在通知栏的到点通知', () {
    clock.advance(const Duration(seconds: 61));
    controller.sync();
    channel.timerEndDismissals = 0;

    controller.start();

    expect(controller.status, TimerStatus.running);
    expect(
      channel.timerEndDismissals,
      greaterThan(0),
      reason: '新一轮开始时应该把上一轮「计时结束」的残留清掉',
    );
  });

  test('手动结束不会误发完成通知', () {
    clock.advance(const Duration(seconds: 30));
    controller.finish();

    expect(controller.status, TimerStatus.finished);
    expect(channel.timerEndNotices, isEmpty);
  });
}
