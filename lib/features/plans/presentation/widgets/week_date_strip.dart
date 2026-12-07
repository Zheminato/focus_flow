import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/app_card.dart';

/// 一周日期选择条。
class WeekDateStrip extends StatelessWidget {
  const WeekDateStrip({
    super.key,
    required this.selectedDay,
    required this.today,
    required this.onSelect,
    required this.hasPlans,
  });

  final DateTime selectedDay;
  final DateTime today;
  final ValueChanged<DateTime> onSelect;

  /// 判断某天是否有计划，用于在日期下方显示小圆点
  final bool Function(DateTime day) hasPlans;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final DateTime weekStart = DateLabels.weekStart(selectedDay);

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
      showShadow: false,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < 7; i++)
            Expanded(
              child: _DayCell(
                day: weekStart.add(Duration(days: i)),
                selected: DateUtils.isSameDay(
                  weekStart.add(Duration(days: i)),
                  selectedDay,
                ),
                isToday: DateUtils.isSameDay(
                  weekStart.add(Duration(days: i)),
                  today,
                ),
                hasPlans: hasPlans(weekStart.add(Duration(days: i))),
                palette: palette,
                scheme: scheme,
                onTap: () => onSelect(weekStart.add(Duration(days: i))),
              ),
            ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.selected,
    required this.isToday,
    required this.hasPlans,
    required this.palette,
    required this.scheme,
    required this.onTap,
  });

  final DateTime day;
  final bool selected;
  final bool isToday;
  final bool hasPlans;
  final AppPalette palette;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color foreground = selected
        ? scheme.onPrimary
        : (isToday ? scheme.primary : palette.textSecondary);
    final Color dotColor = hasPlans
        ? (selected ? scheme.onPrimary : palette.textTertiary)
        : Colors.transparent;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: <Widget>[
            Text(
              DateLabels.weekdayShort(day),
              style: TextStyle(
                fontSize: 10.5,
                height: 1.2,
                fontWeight: FontWeight.w500,
                color: selected ? scheme.primary : palette.textTertiary,
              ),
            ),
            const SizedBox(height: 7),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? scheme.primary : Colors.transparent,
                border: isToday && !selected
                    ? Border.all(color: scheme.primary.withValues(alpha: 0.45))
                    : null,
              ),
              child: Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.1,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: foreground,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
          ],
        ),
      ),
    );
  }
}
