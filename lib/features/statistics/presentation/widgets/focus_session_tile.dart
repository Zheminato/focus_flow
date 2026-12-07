import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../features/timer/domain/timer_mode.dart';
import '../../../../shared/models/focus_session.dart';
import '../../../../shared/utils/date_labels.dart';

/// 一条专注记录：任务名 + 时间 + 模式 + 时长 + 完成状态。
///
/// 历史列表与「某一天的记录」弹层共用同一个组件，保证两处口径一致。
class FocusSessionTile extends StatelessWidget {
  const FocusSessionTile({
    super.key,
    required this.session,
    required this.today,
    this.showDate = false,
  });

  final FocusSession session;

  /// 用于把日期显示成「今天 / 昨天 / 12月1日」
  final DateTime today;

  /// 是否在副标题里带上日期（历史页带，单日弹层不带）
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    final bool completed = session.isCompleted;
    final String when = showDate
        ? DateLabels.relativeTime(session.startedAt, today)
        : DateLabels.time(session.startedAt);

    final List<String> meta = <String>[
      when,
      _modeLabel(copy, session.mode),
      if (session.mode == TimerMode.pomodoro &&
          session.pomodoroCompletedRounds > 0)
        copy.statsPomodoroRounds(session.pomodoroCompletedRounds),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: completed ? 0.12 : 0.06),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              _modeIcon(session.mode),
              size: 16,
              color: completed ? scheme.primary : palette.textTertiary,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  session.planLink?.titleSnapshot ?? session.taskTitleSnapshot,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  meta.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.3,
                    color: palette.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                DateLabels.duration(_minutes(session.actualFocusSeconds)),
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: palette.textPrimary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              Text(
                _statusLabel(copy, session),
                style: TextStyle(
                  fontSize: 10,
                  height: 1.2,
                  color: completed ? scheme.primary : palette.textTertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 秒转分钟，最少 1 分钟，避免出现「0 分钟」
  static int _minutes(int seconds) {
    final int value = (seconds / 60).round();
    return value < 1 ? 1 : value;
  }

  /// 结束状态。
  ///
  /// 正计时本来就没有目标，统一说「已结束」；倒计时和番茄钟才需要区分
  /// 「做满了」「没做满就结束」「中途放弃」，一律写成「未完成」会显得像失败。
  static String _statusLabel(AppCopy copy, FocusSession session) {
    if (session.isCompleted) {
      return copy.statsSessionCompleted;
    }
    if (session.mode == TimerMode.stopwatch) {
      return copy.statsSessionEnded;
    }
    return switch (session.completionReason) {
      FocusEndReason.earlyStop => copy.statsSessionEarlyStop,
      FocusEndReason.abandoned => copy.statsSessionAbandoned,
      FocusEndReason.targetReached => copy.statsSessionCompleted,
    };
  }

  static String _modeLabel(AppCopy copy, TimerMode mode) {
    return switch (mode) {
      TimerMode.stopwatch => copy.timerModeStopwatch,
      TimerMode.countdown => copy.timerModeCountdown,
      TimerMode.pomodoro => copy.timerModePomodoro,
    };
  }

  static IconData _modeIcon(TimerMode mode) {
    return switch (mode) {
      TimerMode.stopwatch => Icons.timer_outlined,
      TimerMode.countdown => Icons.hourglass_bottom_rounded,
      TimerMode.pomodoro => Icons.spa_outlined,
    };
  }
}
