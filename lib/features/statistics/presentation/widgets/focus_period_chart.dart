import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../domain/focus_stats.dart';

/// 本月专注时段分布：四根横向的条形。
///
/// 选横向条而不是环形：四个时段本身是从早到晚的顺序，横条读起来更直接，
/// 也不会和上面的今日饼图抢视觉。颜色只用主色的四档透明度，
/// 深浅主题与自定义主色下都自然协调。
class FocusPeriodChart extends StatelessWidget {
  const FocusPeriodChart({
    super.key,
    required this.periods,
    required this.copy,
  });

  final List<PeriodFocus> periods;
  final AppCopy copy;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final int total = periods.fold<int>(
      0,
      (int sum, PeriodFocus item) => sum + item.seconds,
    );
    final int maxSeconds = periods.fold<int>(
      0,
      (int value, PeriodFocus item) =>
          item.seconds > value ? item.seconds : value,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int i = 0; i < periods.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(height: 12),
          _PeriodRow(
            period: periods[i],
            color: scheme.primary.withValues(
              alpha: <double>[0.30, 0.48, 0.68, 1.0][i % 4],
            ),
            maxSeconds: maxSeconds,
            totalSeconds: total,
            copy: copy,
            palette: palette,
          ),
        ],
      ],
    );
  }
}

class _PeriodRow extends StatelessWidget {
  const _PeriodRow({
    required this.period,
    required this.color,
    required this.maxSeconds,
    required this.totalSeconds,
    required this.copy,
    required this.palette,
  });

  final PeriodFocus period;
  final Color color;
  final int maxSeconds;
  final int totalSeconds;
  final AppCopy copy;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    final double ratio = maxSeconds <= 0
        ? 0
        : (period.seconds / maxSeconds).clamp(0.0, 1.0);
    final String percent = totalSeconds <= 0
        ? '0%'
        : DateLabels.percent(period.ratio);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              copy.statsPeriodName(period.period),
              style: TextStyle(
                fontSize: 12,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              period.period.range,
              style: TextStyle(
                fontSize: 9.5,
                height: 1.2,
                color: palette.textTertiary,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
            const Spacer(),
            Text(
              copy.statsPeriodValue(
                DateLabels.duration(period.minutes),
                percent,
              ),
              style: TextStyle(
                fontSize: 11,
                height: 1.2,
                color: period.seconds > 0
                    ? palette.textSecondary
                    : palette.textTertiary,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double width = constraints.maxWidth;
            return Stack(
              children: <Widget>[
                Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: palette.track,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOut,
                  height: 8,
                  width: period.seconds <= 0
                      ? 0
                      : (width * ratio).clamp(4.0, width),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}
