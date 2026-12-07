import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/copy_provider.dart';
import '../../../../app/state/app_state.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/utils/feedback.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/progress.dart';
import 'focus_goal_sheet.dart';

class DesktopTodaySummary extends StatelessWidget {
  const DesktopTodaySummary({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final copy = CopyScope.of(context);
    final done = state.doneTodayPlanCount;
    final total = state.todayPlanCount;
    final goal = state.focusGoalMinutes;
    final minutes = state.todayFocusMinutes;
    final remaining = (goal - minutes).clamp(0, goal);
    final label = theme.textTheme.bodySmall?.copyWith(
      color: palette.textSecondary,
    );

    return KeyedSubtree(
      key: const ValueKey('windows-home-summary'),
      child: AppCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '今日概况',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(copy.homeMiniTaskLabel, style: label),
                Text('$done / $total', style: theme.textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 6),
            AppProgressBar(value: total == 0 ? 0 : done / total),
            const SizedBox(height: 10),
            Divider(color: palette.border),
            Wrap(
              spacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(copy.homeFocusTitle, style: label),
                TextButton(
                  key: const ValueKey('windows-home-edit-focus-goal'),
                  onPressed: () => showFocusGoalSheet(
                    context,
                    initialMinutes: goal,
                    onSubmit: (value) {
                      state.setFocusGoalMinutes(value);
                      showAppToast(context, copy.homeFocusGoalSavedToast);
                    },
                  ),
                  child: Text(copy.focusGoalTag(DateLabels.duration(goal))),
                ),
              ],
            ),
            Text(
              DateLabels.duration(minutes),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            AppProgressBar(value: state.todayFocusProgress),
            const SizedBox(height: 6),
            Text(
              remaining == 0
                  ? copy.focusGoalReached
                  : copy.focusRemaining(DateLabels.duration(remaining)),
              style: label,
            ),
            const SizedBox(height: 10),
            Divider(color: palette.border),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(
                  Icons.local_fire_department_rounded,
                  size: 16,
                  color: palette.textSecondary,
                ),
                Text(copy.homeMiniStreakLabel, style: label),
                Text(
                  copy.homeStreakValue(state.streakDays),
                  style: theme.textTheme.titleSmall,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
