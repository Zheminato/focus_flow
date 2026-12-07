import 'package:flutter_test/flutter_test.dart';

import 'package:focus_flow/features/statistics/domain/focus_stats.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/focus_session.dart';

/// V0.6.0 统计口径：今日饼图 + 本月时段分布。
///
/// 两张图必须和累计时长、月度卡片对得上，所以这里除了各自的拆分逻辑，
/// 还专门断言「分块之和 == 总时长」。
void main() {
  FocusSession session({
    required DateTime start,
    required DateTime end,
    int? actualSeconds,
    String title = '读完第三章',
    TimerMode mode = TimerMode.countdown,
    FocusEndReason reason = FocusEndReason.targetReached,
  }) {
    final int span = end.difference(start).inSeconds;
    final int actual = actualSeconds ?? span;
    return FocusSession(
      id: 'fs_${start.millisecondsSinceEpoch}_${title.hashCode}',
      taskId: 't1',
      taskTitleSnapshot: title,
      mode: mode,
      startedAt: start,
      endedAt: end,
      actualFocusSeconds: actual,
      targetSeconds: actual,
      completionReason: reason,
      createdAt: end,
    );
  }

  FocusSession minutes({
    required DateTime start,
    int minutes = 25,
    String title = '读完第三章',
  }) {
    return session(
      start: start,
      end: start.add(Duration(minutes: minutes)),
      title: title,
    );
  }

  group('今日专注分布', () {
    test('同名任务合并，百分比以当天总时长为分母', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: <FocusSession>[
          minutes(start: DateTime(2026, 12, 3, 9), minutes: 30, title: '写报告'),
          minutes(start: DateTime(2026, 12, 3, 14), minutes: 10, title: '写报告'),
          minutes(start: DateTime(2026, 12, 3, 20), minutes: 20, title: '读书'),
          // 昨天的记录不进今天的饼图
          minutes(start: DateTime(2026, 12, 2, 9), minutes: 60, title: '旧任务'),
        ],
      );

      final List<FocusSlice> slices = stats.todaySlices;
      expect(slices.length, 2);
      expect(slices.first.title, '写报告');
      expect(slices.first.seconds, 40 * 60);
      expect(slices.first.ratio, closeTo(40 / 60, 1e-9));
      expect(slices.last.title, '读书');
      expect(slices.last.ratio, closeTo(20 / 60, 1e-9));
      expect(
        slices.fold<double>(0, (double a, FocusSlice s) => a + s.ratio),
        closeTo(1, 1e-9),
      );
    });

    test('超过 5 项时只列前 5 项，其余合并为其他，总时长不变', () {
      final List<FocusSession> sessions = <FocusSession>[
        for (int i = 0; i < 7; i++)
          minutes(
            start: DateTime(2026, 12, 3, 8 + i),
            minutes: (7 - i) * 5,
            title: '任务$i',
          ),
      ];
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: sessions,
      );

      final List<FocusSlice> slices = stats.slicesOn(
        DateTime(2026, 12, 3),
        otherLabel: '其他',
      );
      expect(slices.length, 6, reason: '前 5 项 + 其他');
      expect(slices.take(5).every((FocusSlice s) => !s.isOther), isTrue);
      expect(slices.last.isOther, isTrue);
      expect(slices.last.title, '其他');
      expect(
        slices.fold<int>(0, (int a, FocusSlice s) => a + s.seconds),
        stats.todaySeconds,
        reason: '合并不能丢掉时长',
      );
      // 前 5 项是 35/30/25/20/15 分钟，剩下 10 + 5
      expect(slices.last.seconds, 15 * 60);
    });

    test('没有记录时返回空列表，不产生空饼图数据', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: const <FocusSession>[],
      );
      expect(stats.todaySlices, isEmpty);
      expect(stats.slicesOn(DateTime(2026, 12, 3)), isEmpty);
    });

    test('跨午夜的记录只把今天那一部分算进饼图', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 2),
        sessions: <FocusSession>[
          session(
            start: DateTime(2026, 12, 1, 23, 40),
            end: DateTime(2026, 12, 2, 0, 20),
            title: '夜间收尾',
            mode: TimerMode.stopwatch,
          ),
        ],
      );

      final List<FocusSlice> slices = stats.todaySlices;
      expect(slices.single.seconds, stats.todaySeconds);
      expect(slices.single.seconds, 20 * 60);
      expect(slices.single.title, '夜间收尾');
    });

    test('任务改名或删除后仍按历史标题快照分组', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: <FocusSession>[
          minutes(start: DateTime(2026, 12, 3, 9), minutes: 25, title: '旧名字'),
          minutes(start: DateTime(2026, 12, 3, 10), minutes: 25, title: '旧名字'),
        ],
      );
      expect(stats.todaySlices.single.title, '旧名字');
      expect(stats.todaySlices.single.seconds, 50 * 60);
    });
  });

  group('本月专注时段分布', () {
    test('四个时段各自累加，占比之和为 1', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: <FocusSession>[
          minutes(start: DateTime(2026, 12, 2, 2), minutes: 60), // 凌晨
          minutes(start: DateTime(2026, 12, 2, 8), minutes: 30), // 上午
          minutes(start: DateTime(2026, 12, 2, 15), minutes: 45), // 下午
          minutes(start: DateTime(2026, 12, 2, 21), minutes: 90), // 晚上
        ],
      );

      final List<PeriodFocus> periods = stats.monthPeriods(
        DateTime(2026, 12),
      );
      expect(periods.length, 4);
      expect(periods[0].period, DayPeriod.dawn);
      expect(periods[0].seconds, 60 * 60);
      expect(periods[1].seconds, 30 * 60);
      expect(periods[2].seconds, 45 * 60);
      expect(periods[3].seconds, 90 * 60);
      expect(
        periods.fold<double>(0, (double a, PeriodFocus p) => a + p.ratio),
        closeTo(1, 1e-9),
      );
      expect(periods.fold<int>(0, (int a, PeriodFocus p) => a + p.seconds),
          stats.monthSeconds(DateTime(2026, 12)));
    });

    test('跨时段会话按实际重叠秒数拆分（11:00-13:00）', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 2),
        sessions: <FocusSession>[
          session(
            start: DateTime(2026, 12, 2, 11),
            end: DateTime(2026, 12, 2, 13),
            mode: TimerMode.stopwatch,
          ),
        ],
      );

      expect(stats.periodSeconds(DateTime(2026, 12), DayPeriod.morning),
          60 * 60);
      expect(stats.periodSeconds(DateTime(2026, 12), DayPeriod.afternoon),
          60 * 60);
    });

    test('跨午夜会话分别落在晚上与凌晨', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 2),
        sessions: <FocusSession>[
          session(
            start: DateTime(2026, 12, 1, 23),
            end: DateTime(2026, 12, 2, 1),
            mode: TimerMode.stopwatch,
          ),
        ],
      );

      expect(stats.periodSeconds(DateTime(2026, 12), DayPeriod.evening),
          60 * 60);
      expect(stats.periodSeconds(DateTime(2026, 12), DayPeriod.dawn), 60 * 60);
      // 12/01 晚上 + 12/02 凌晨
      expect(stats.periodSeconds(DateTime(2026, 12), DayPeriod.morning), 0);
    });

    test('跨月会话只统计本月实际发生的那一段', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 1),
        sessions: <FocusSession>[
          session(
            start: DateTime(2026, 11, 30, 23, 50),
            end: DateTime(2026, 12, 1, 0, 10),
            mode: TimerMode.stopwatch,
          ),
        ],
      );

      // 12 月：00:00-00:10 → 凌晨 10 分钟
      expect(stats.periodSeconds(DateTime(2026, 12), DayPeriod.dawn),
          10 * 60);
      expect(stats.periodSeconds(DateTime(2026, 12), DayPeriod.evening), 0);
      // 11 月：23:50-24:00 → 晚上 10 分钟
      expect(stats.periodSeconds(DateTime(2026, 11), DayPeriod.evening),
          10 * 60);
      // 两个月相加等于这条会话的总时长
      expect(
        stats.periodSeconds(DateTime(2026, 11), DayPeriod.evening) +
            stats.periodSeconds(DateTime(2026, 12), DayPeriod.dawn),
        20 * 60,
      );
    });

    test('暂停时间不计入：只分配实际专注秒数', () {
      // 墙钟 40 分钟，其中暂停 15 分钟，实际专注 25 分钟
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: <FocusSession>[
          session(
            start: DateTime(2026, 12, 3, 9),
            end: DateTime(2026, 12, 3, 9, 40),
            actualSeconds: 25 * 60,
            mode: TimerMode.stopwatch,
          ),
        ],
      );

      final int periodTotal = stats
          .monthPeriods(DateTime(2026, 12))
          .fold<int>(0, (int a, PeriodFocus p) => a + p.seconds);
      expect(periodTotal, 25 * 60);
      expect(stats.periodSeconds(DateTime(2026, 12), DayPeriod.morning),
          25 * 60);
    });

    test('番茄钟休息时间不会单独产生时段记录', () {
      // 休息阶段不写 focus_sessions；这里只有两个工作阶段
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: <FocusSession>[
          minutes(start: DateTime(2026, 12, 3, 9), minutes: 25),
          minutes(start: DateTime(2026, 12, 3, 10), minutes: 25),
        ],
      );
      expect(
        stats
            .monthPeriods(DateTime(2026, 12))
            .fold<int>(0, (int a, PeriodFocus p) => a + p.seconds),
        50 * 60,
      );
      expect(stats.monthCount(DateTime(2026, 12)), 2);
    });

    test('空月份四个时段都是 0，不崩', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: const <FocusSession>[],
      );
      final List<PeriodFocus> periods = stats.monthPeriods(
        DateTime(2026, 12),
      );
      expect(periods.every((PeriodFocus p) => p.seconds == 0), isTrue);
      expect(periods.every((PeriodFocus p) => p.ratio == 0), isTrue);
    });
  });
}
