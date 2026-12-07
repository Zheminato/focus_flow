import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/state/app_state.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/app_card.dart';

/// 今日完成情况：环形进度 + 一句鼓励。
class TodayCompletionCard extends StatelessWidget {
  const TodayCompletionCard({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final AppCopy copy = CopyScope.of(context);

    final int done = state.doneTodayPlanCount;
    final int total = state.todayPlanCount;
    final double progress = state.todayPlanProgress;
    final int left = total - done;

    return AppCard(
      color: scheme.primary.withValues(alpha: 0.075),
      showBorder: false,
      showShadow: false,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 62,
            height: 62,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: progress),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutCubic,
                  builder: (BuildContext context, double value, Widget? child) {
                    return SizedBox(
                      width: 62,
                      height: 62,
                      child: CircularProgressIndicator(
                        value: value,
                        strokeWidth: 6,
                        strokeCap: StrokeCap.round,
                        color: scheme.primary,
                        backgroundColor: scheme.primary.withValues(alpha: 0.14),
                      ),
                    );
                  },
                ),
                Text(
                  DateLabels.percent(progress),
                  style: textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(copy.homeCompletionTitle, style: textTheme.titleMedium),
                const SizedBox(height: 5),
                Text(
                  copy.homeCompletionSummary(done, left),
                  style: textTheme.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  copy.homeEncouragement(progress),
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.primary,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
