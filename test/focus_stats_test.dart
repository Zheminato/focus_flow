import 'package:flutter_test/flutter_test.dart';

import 'package:focus_flow/features/statistics/domain/focus_stats.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/focus_session.dart';

/// 统计口径测试。
///
/// 统计页不自己算数，所有数字都来自 [FocusStats]，因此这里把「跨午夜、
/// 跨月、跨年、闰年、空数据」这些容易算错的情况全部固定在测试里。
void main() {
  FocusSession session({
    required DateTime start,
    int minutes = 25,
    TimerMode mode = TimerMode.countdown,
    FocusEndReason reason = FocusEndReason.targetReached,
    String title = '读完第三章',
    String? taskId = 't1',
  }) {
    final int seconds = minutes * 60;
    return FocusSession(
      id: 'fs_${start.millisecondsSinceEpoch}_${mode.name}',
      taskId: taskId,
      taskTitleSnapshot: title,
      mode: mode,
      startedAt: start,
      endedAt: start.add(Duration(seconds: seconds)),
      actualFocusSeconds: seconds,
      targetSeconds: seconds,
      completionReason: reason,
      createdAt: start.add(Duration(seconds: seconds)),
    );
  }

  group('累计', () {
    test('次数、总时长、有记录天数、日均', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: <FocusSession>[
          session(start: DateTime(2026, 12, 1, 9), minutes: 25),
          session(start: DateTime(2026, 12, 1, 14), minutes: 35),
          session(start: DateTime(2026, 12, 3, 10), minutes: 60),
        ],
      );

      expect(stats.totalCount, 3);
      expect(stats.totalSeconds, (25 + 35 + 60) * 60);
      expect(stats.activeDayCount, 2);
      // 日均只除以「有记录的天数」，不被空白天数稀释
      expect(stats.averageDailySeconds, (120 * 60 / 2).round());
    });

    test('连续天数：今天有记录从今天数', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: <FocusSession>[
          session(start: DateTime(2026, 12, 3, 9)),
          session(start: DateTime(2026, 12, 2, 9)),
          session(start: DateTime(2026, 12, 1, 9)),
        ],
      );
      expect(stats.streakDays, 3);
    });

    test('连续天数：今天还没练，从昨天往前数，不清零', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 4),
        sessions: <FocusSession>[
          session(start: DateTime(2026, 12, 3, 9)),
          session(start: DateTime(2026, 12, 2, 9)),
        ],
      );
      expect(stats.streakDays, 2);
    });

    test('断过一天就从断点截断', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 5),
        sessions: <FocusSession>[
          session(start: DateTime(2026, 12, 5, 9)),
          session(start: DateTime(2026, 12, 4, 9)),
          // 12-03 空着
          session(start: DateTime(2026, 12, 2, 9)),
        ],
      );
      expect(stats.streakDays, 2);
    });
  });

  group('当日', () {
    test('今日时长与次数只算今天', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: <FocusSession>[
          session(start: DateTime(2026, 12, 3, 9), minutes: 25),
          session(start: DateTime(2026, 12, 3, 20), minutes: 45),
          session(start: DateTime(2026, 12, 2, 9), minutes: 60),
        ],
      );
      expect(stats.todaySeconds, 70 * 60);
      expect(stats.todayCount, 2);
      expect(stats.sessionsOn(DateTime(2026, 12, 3)).length, 2);
    });

    test('空数据时全部为 0，不会崩', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: const <FocusSession>[],
      );
      expect(stats.isEmpty, isTrue);
      expect(stats.totalCount, 0);
      expect(stats.totalSeconds, 0);
      expect(stats.averageDailySeconds, 0);
      expect(stats.todaySeconds, 0);
      expect(stats.streakDays, 0);
      expect(stats.monthSeconds(DateTime(2026, 12)), 0);
      expect(stats.yearSeconds(2026), 0);
      expect(stats.recentDays(7).length, 7);
      expect(stats.earliestDay, DateTime(2026, 12, 3));
    });
  });

  group('跨天与跨月', () {
    test('跨午夜的专注按实际时间段拆到两天，总量不变', () {
      final FocusSession crossing = FocusSession(
        id: 'cross',
        taskId: 't1',
        taskTitleSnapshot: '写报告',
        mode: TimerMode.stopwatch,
        startedAt: DateTime(2026, 12, 1, 23, 40),
        endedAt: DateTime(2026, 12, 2, 0, 20),
        actualFocusSeconds: 40 * 60,
        targetSeconds: 0,
        completionReason: FocusEndReason.earlyStop,
        createdAt: DateTime(2026, 12, 2, 0, 20),
      );
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 2),
        sessions: <FocusSession>[crossing],
      );

      expect(stats.secondsOn(DateTime(2026, 12, 1)), 20 * 60);
      expect(stats.secondsOn(DateTime(2026, 12, 2)), 20 * 60);
      expect(stats.totalSeconds, 40 * 60, reason: '拆开只是归属不同，总量必须一致');
      // 次数记在会话开始那天
      expect(stats.countOn(DateTime(2026, 12, 1)), 1);
      expect(stats.countOn(DateTime(2026, 12, 2)), 0);
      expect(stats.earliestDay, DateTime(2026, 12, 1));
    });

    test('跨月的记录分别计入两个月的统计', () {
      final FocusSession crossing = FocusSession(
        id: 'cross-month',
        taskId: null,
        taskTitleSnapshot: '收尾',
        mode: TimerMode.stopwatch,
        startedAt: DateTime(2026, 11, 30, 23, 50),
        endedAt: DateTime(2026, 12, 1, 0, 10),
        actualFocusSeconds: 20 * 60,
        targetSeconds: 0,
        completionReason: FocusEndReason.earlyStop,
        createdAt: DateTime(2026, 12, 1, 0, 10),
      );
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 1),
        sessions: <FocusSession>[crossing],
      );

      expect(stats.monthSeconds(DateTime(2026, 11)), 10 * 60);
      expect(stats.monthSeconds(DateTime(2026, 12)), 10 * 60);
    });

    test('跨年的记录分别计入两年的统计', () {
      final FocusSession crossing = FocusSession(
        id: 'cross-year',
        taskId: null,
        taskTitleSnapshot: '跨年',
        mode: TimerMode.stopwatch,
        startedAt: DateTime(2025, 12, 31, 23, 40),
        endedAt: DateTime(2026, 1, 1, 0, 20),
        actualFocusSeconds: 40 * 60,
        targetSeconds: 0,
        completionReason: FocusEndReason.earlyStop,
        createdAt: DateTime(2026, 1, 1, 0, 20),
      );
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 1, 1),
        sessions: <FocusSession>[crossing],
      );

      expect(stats.yearSeconds(2025), 20 * 60);
      expect(stats.yearSeconds(2026), 20 * 60);
    });
  });

  group('日 / 周 / 月 / 年分布', () {
    test('日视图按区间补 0', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 7),
        sessions: <FocusSession>[
          session(start: DateTime(2026, 12, 5, 9), minutes: 30),
        ],
      );

      final List<DailyFocus> week = stats.recentDays(7);
      expect(week.length, 7);
      expect(week.last.day, DateTime(2026, 12, 7));
      expect(week.first.day, DateTime(2026, 12, 1));
      expect(week.where((DailyFocus d) => d.seconds > 0).length, 1);
      expect(week[4].minutes, 30);
    });

    test('月视图整月覆盖，闰年 2 月是 29 天', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2024, 2, 10),
        sessions: <FocusSession>[
          session(start: DateTime(2024, 2, 1, 9), minutes: 10),
          session(start: DateTime(2024, 2, 29, 9), minutes: 20),
        ],
      );

      expect(stats.monthDays(DateTime(2024, 2)).length, 29);
      expect(stats.monthSeconds(DateTime(2024, 2)), 30 * 60);
      expect(stats.monthActiveDays(DateTime(2024, 2)), 2);
      // 平年 2 月是 28 天
      expect(stats.monthDays(DateTime(2026, 2)).length, 28);
    });

    test('月度次数按记录条数算，同一天两次就是两次', () {
      // 之前的月度卡片把「有记录的天数」当成次数，同一天做两次只显示 1 次，
      // 和「累计时长 4 分钟」对不上。
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 2),
        sessions: <FocusSession>[
          session(start: DateTime(2026, 12, 2, 9), minutes: 10),
          session(start: DateTime(2026, 12, 2, 14), minutes: 20),
          session(start: DateTime(2026, 12, 1, 9), minutes: 5),
        ],
      );

      expect(stats.monthCount(DateTime(2026, 12)), 3);
      expect(stats.monthActiveDays(DateTime(2026, 12)), 2);
      expect(stats.monthCount(DateTime(2026, 11)), 0);
    });

    test('跨月的记录只算在开始的月份', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 1),
        sessions: <FocusSession>[
          session(start: DateTime(2026, 11, 30, 23, 50), minutes: 20),
        ],
      );

      expect(stats.monthCount(DateTime(2026, 11)), 1);
      expect(stats.monthCount(DateTime(2026, 12)), 0);
      // 时长则如实拆到两天 / 两个月
      expect(stats.monthSeconds(DateTime(2026, 11)), 10 * 60);
      expect(stats.monthSeconds(DateTime(2026, 12)), 10 * 60);
    });

    test('年视图固定 12 项，只在有记录的月份取值', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 31),
        sessions: <FocusSession>[
          session(start: DateTime(2026, 3, 5, 9), minutes: 30),
          session(start: DateTime(2026, 3, 6, 9), minutes: 30),
          session(start: DateTime(2026, 8, 1, 9), minutes: 15),
        ],
      );

      final List<MonthlyFocus> months = stats.yearMonths(2026);
      expect(months.length, 12);
      expect(months[0].month, DateTime(2026, 1));
      expect(months[2].seconds, 60 * 60);
      expect(months[7].seconds, 15 * 60);
      expect(months[0].seconds, 0);
      expect(stats.yearSeconds(2026), 75 * 60);
    });

    test('secondsBetween 含首尾两天', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: <FocusSession>[
          session(start: DateTime(2026, 12, 1, 9), minutes: 10),
          session(start: DateTime(2026, 12, 3, 9), minutes: 20),
          session(start: DateTime(2026, 12, 4, 9), minutes: 40),
        ],
      );
      expect(stats.secondsBetween(DateTime(2026, 12, 1), DateTime(2026, 12, 3)),
          30 * 60);
      expect(stats.secondsBetween(DateTime(2026, 12, 4), DateTime(2026, 12, 4)),
          40 * 60);
    });
  });

  group('记录列表', () {
    test('按开始时间倒序，最新在最上面', () {
      final FocusStats stats = FocusStats(
        today: DateTime(2026, 12, 3),
        sessions: <FocusSession>[
          session(start: DateTime(2026, 12, 1, 9)),
          session(start: DateTime(2026, 12, 3, 9)),
          session(start: DateTime(2026, 12, 2, 9)),
        ],
      );
      expect(
        stats.sessions.map((FocusSession s) => s.startedAt.day).toList(),
        <int>[3, 2, 1],
      );
    });
  });
}
