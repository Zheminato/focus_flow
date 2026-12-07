import 'package:flutter_test/flutter_test.dart';

import 'package:focus_flow/app/copy/app_copy.dart';
import 'package:focus_flow/app/copy/lazy_copy.dart';
import 'package:focus_flow/app/copy/minimal_copy.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/application/timer_surface_sync.dart';
import 'package:focus_flow/features/timer/data/timer_surface_channel.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';

import 'support/fake_clock.dart';

/// 「今日计划」组件的推送数据。
///
/// 组件本身怎么画由 Android 那边的 instrumentation 测（RemoteViews 只能在真机
/// inflate 才看得出白名单问题）；这里盯的是**送到原生手里的那几行字**：
/// 该列哪些、该不该显示「还有 N 项」、空和全做完是不是两句话。
class _RecordingChannel extends TimerSurfaceChannel {
  final List<Map<String, Object?>> pushes = <Map<String, Object?>>[];

  @override
  Future<void> pushWidget(Map<String, Object?> state) async {
    pushes.add(state);
  }

  @override
  Future<void> pushNotification(Map<String, Object?>? state) async {}

  @override
  void listen({
    required void Function(String action) onAction,
    void Function(bool granted)? onPermissionResult,
  }) {}

  @override
  Future<bool> nativeAvailable() async => false;

  @override
  Future<String?> consumePendingAction() async => null;

  Map<String, Object?> get last => pushes.last;
}

void main() {
  final DateTime today = DateTime(2026, 12, 2);

  PlanEntry plan(String title, int hour, {bool done = false}) => PlanEntry(
    id: title,
    title: title,
    at: DateTime(today.year, today.month, today.day, hour),
    isDone: done,
    createdAt: today,
  );

  ({TimerSurfaceSync sync, _RecordingChannel channel}) build({
    required List<PlanEntry> plans,
    AppCopy? copy,
  }) {
    final FakeClock clock = FakeClock(DateTime(2026, 12, 2, 10));
    final TimerController controller = TimerController(clock: clock);
    addTearDown(controller.dispose);
    final _RecordingChannel channel = _RecordingChannel();
    final TimerSurfaceSync sync = TimerSurfaceSync(
      controller: controller,
      copyOf: () => copy ?? MinimalCopy(),
      todayMinutesOf: () => 0,
      goalMinutesOf: () => 120,
      plansOf: () => plans,
      isDark: () => false,
      channel: channel,
    );
    sync.start();
    addTearDown(sync.stop);
    return (sync: sync, channel: channel);
  }

  test('没有计划时走空状态，文案与提示都给原生', () {
    final _RecordingChannel channel = build(plans: <PlanEntry>[]).channel;
    expect(channel.last['plansTitle'], '今日计划');
    expect(channel.last['plansCount'], '0/0');
    expect(channel.last['plansProgress'], 0);
    expect(channel.last['plansEmptyText'], '今天还没有安排');
    expect(channel.last['plansEmptyHint'], '点一下安排今天');
    // 空状态不该再塞计划行，也不该有底部出口，否则原生会同时画出两套
    expect(channel.last.containsKey('planLine1'), isFalse);
    expect(channel.last.containsKey('plansFooter'), isFalse);
  });

  test('只列没做完的，时间和标题分开送', () {
    final _RecordingChannel channel = build(
      plans: <PlanEntry>[
        plan('写方案', 9, done: true),
        plan('回邮件', 14),
        plan('买菜', 18),
      ],
    ).channel;
    expect(channel.last['plansCount'], '1/3');
    // 一条做完、两条没做 → 进度 33%
    expect(channel.last['plansProgress'], 33);
    expect(channel.last['planTime1'], '14:00');
    expect(channel.last['planLine1'], '回邮件');
    expect(channel.last['planTime2'], '18:00');
    expect(channel.last['planLine2'], '买菜');
    expect(channel.last['plansFooter'], '查看全部 ›');
    // 只有两件事没做完，第三行不该出现一个空串
    expect(channel.last.containsKey('planLine3'), isFalse);
    expect(channel.last.containsKey('planTime3'), isFalse);
  });

  test('按时间升序排，不按录入顺序', () {
    final _RecordingChannel channel = build(
      plans: <PlanEntry>[
        plan('晚上', 20),
        plan('早上', 8),
        plan('中午', 12),
      ],
    ).channel;
    expect(channel.last['planTime1'], '08:00');
    expect(channel.last['planLine1'], '早上');
    expect(channel.last['planTime2'], '12:00');
    expect(channel.last['planLine2'], '中午');
    expect(channel.last['planTime3'], '20:00');
    expect(channel.last['planLine3'], '晚上');
  });

  test('超过三行时第三行换成汇总，且不带时间', () {
    final _RecordingChannel channel = build(
      plans: <PlanEntry>[
        plan('一', 8),
        plan('二', 9),
        plan('三', 10),
        plan('四', 11),
        plan('五', 12),
      ],
    ).channel;
    expect(channel.last['planTime1'], '08:00');
    expect(channel.last['planLine1'], '一');
    expect(channel.last['planLine2'], '二');
    // 汇总行没有具体时间，原生据此去掉圆点和时间列
    expect(channel.last['planLine3'], '还有 3 项没做');
    expect(channel.last.containsKey('planTime3'), isFalse);
    expect(channel.last['plansCount'], '0/5');
  });

  test('全部做完时不说「没有安排」，进度拉满', () {
    final _RecordingChannel channel = build(
      plans: <PlanEntry>[
        plan('写方案', 9, done: true),
        plan('回邮件', 14, done: true),
      ],
    ).channel;
    expect(channel.last['plansCount'], '2/2');
    expect(channel.last['plansProgress'], 100);
    expect(channel.last['plansEmptyText'], '今天的都做完了');
    expect(channel.last['plansEmptyHint'], '点一下看看今天做了什么');
  });

  test('摆烂风格用另一套文案', () {
    final _RecordingChannel channel = build(
      plans: <PlanEntry>[],
      copy: LazyCopy(),
    ).channel;
    expect(channel.last['plansTitle'], '今天还得干这些');
    expect(channel.last['plansEmptyText'], '今天啥也没排，那就躺着');
    expect(channel.last['plansEmptyHint'], '点一下，随便排两件');
  });

  test('计划变化会重新推送组件', () {
    final List<PlanEntry> plans = <PlanEntry>[plan('写方案', 9)];
    final ({TimerSurfaceSync sync, _RecordingChannel channel}) built = build(
      plans: plans,
    );
    expect(built.channel.last['planLine2'], isNull);
    expect(built.channel.last['plansProgress'], 0);

    // 勾掉 / 新增 / 同步来的一条，都是走 refresh() 把新数据推下去
    plans.add(plan('回邮件', 14));
    built.sync.refresh();
    expect(built.channel.last['planTime2'], '14:00');
    expect(built.channel.last['planLine2'], '回邮件');
    expect(built.channel.last['plansCount'], '0/2');
  });

  test('勾掉一条后进度与计数一起变', () {
    final List<PlanEntry> plans = <PlanEntry>[plan('写方案', 9)];
    final ({TimerSurfaceSync sync, _RecordingChannel channel}) built = build(
      plans: plans,
    );
    plans[0] = plan('写方案', 9, done: true);
    built.sync.refresh();
    expect(built.channel.last['plansCount'], '1/1');
    expect(built.channel.last['plansProgress'], 100);
    expect(built.channel.last['plansEmptyText'], '今天的都做完了');
  });
}
