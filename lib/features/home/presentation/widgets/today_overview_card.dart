import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/state/app_state.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/progress.dart';
import '../../../../shared/utils/feedback.dart';
import 'focus_goal_sheet.dart';

/// 今日专注概览：专注时长、目标进度、完成任务数与连续天数。
class TodayOverviewCard extends StatelessWidget {
  const TodayOverviewCard({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final AppCopy copy = CopyScope.of(context);

    final int focusMinutes = state.todayFocusMinutes;
    final int goal = state.focusGoalMinutes;
    final int remaining = (goal - focusMinutes).clamp(0, goal);
    final int done = state.doneTodayPlanCount;
    final int total = state.todayPlanCount;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  copy.homeFocusTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium?.copyWith(
                    color: palette.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // 目标可以自己定：点一下弹层，改完立刻生效
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showFocusGoalSheet(
                  context,
                  initialMinutes: goal,
                  onSubmit: (int minutes) {
                    state.setFocusGoalMinutes(minutes);
                    showAppToast(context, copy.homeFocusGoalSavedToast);
                  },
                ),
                child: Tooltip(
                  message: copy.homeFocusGoalEditTooltip,
                  child: TagPill(
                    label: copy.focusGoalTag(DateLabels.duration(goal)),
                    icon: Icons.flag_rounded,
                    // 末尾一个小铅笔：不点一下很难看出这个标签是可编辑的
                    trailingIcon: Icons.edit_rounded,
                    color: scheme.primary,
                    background: scheme.primary.withValues(alpha: 0.09),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              // 窄屏 / 字体放大时让主数字自己缩一点，而不是把右侧百分比挤出去
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    DateLabels.duration(focusMinutes),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 27,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.9,
                      color: palette.textPrimary,
                      fontFeatures:
                          const <FontFeature>[FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                DateLabels.percent(state.todayFocusProgress),
                style: textTheme.labelLarge?.copyWith(color: scheme.primary),
              ),
            ],
          ),
          const SizedBox(height: 14),
          AppProgressBar(value: state.todayFocusProgress),
          const SizedBox(height: 10),
          Text(
            remaining == 0
                ? copy.focusGoalReached
                : copy.focusRemaining(DateLabels.duration(remaining)),
            style: textTheme.bodySmall?.copyWith(color: palette.textTertiary),
          ),
          const SizedBox(height: 16),
          Container(height: 1, color: palette.border),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: _MiniStat(
                  icon: Icons.checklist_rounded,
                  label: copy.homeMiniTaskLabel,
                  value: '$done / $total',
                ),
              ),
              Container(width: 1, height: 28, color: palette.border),
              Expanded(
                child: _MiniStat(
                  icon: Icons.local_fire_department_rounded,
                  label: copy.homeMiniStreakLabel,
                  value: copy.homeStreakValue(state.streakDays),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Icon(icon, size: 16, color: palette.textTertiary),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelSmall?.copyWith(
                  color: palette.textTertiary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: palette.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
