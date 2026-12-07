import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/app_card.dart';

/// 可展开的完整月历。
///
/// 与上方的周日期条是同一份数据、同一种选中规则，只是看的时间跨度不同：
/// - 行数按当月实际周数自适应（4 / 5 / 6 行），不写死高度；
/// - 左右滑动切上 / 下个月，跨年只是月份 +1 / -1 的自然结果；
/// - 今天用描边圈出、选中用实心圆，两者可同时看出区别；
/// - 有计划的日子下面有一个小圆点；
/// - 点某一天就把下方列表切到那一天。
///
/// 手势只认横向：竖向拖动仍然交给外层列表滚动，不会互相抢。
class MonthCalendar extends StatelessWidget {
  const MonthCalendar({
    super.key,
    required this.month,
    required this.selectedDay,
    required this.today,
    required this.hasPlans,
    required this.onSelect,
    required this.onMonthChange,
  });

  /// 当前显示的月份（只用 year / month，取该月 1 号即可）
  final DateTime month;

  final DateTime selectedDay;
  final DateTime today;
  final bool Function(DateTime day) hasPlans;
  final ValueChanged<DateTime> onSelect;

  /// -1 上个月，+1 下个月
  final ValueChanged<int> onMonthChange;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    final DateTime first = DateTime(month.year, month.month);
    final int offset = first.weekday - 1; // 周一为 0
    final int daysInMonth = DateUtils.getDaysInMonth(month.year, month.month);
    final int rows = ((offset + daysInMonth) / 7).ceil();

    return AppCard(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
      showShadow: false,
      child: GestureDetector(
        // 只处理横向滑动：竖向留给外层列表
        onHorizontalDragEnd: (DragEndDetails details) {
          final double velocity = details.primaryVelocity ?? 0;
          if (velocity > 220) {
            onMonthChange(-1);
          } else if (velocity < -220) {
            onMonthChange(1);
          }
        },
        behavior: HitTestBehavior.opaque,
        child: Column(
          children: <Widget>[
            Row(
              children: <Widget>[
                for (int i = 0; i < 7; i++)
                  Expanded(
                    child: Center(
                      child: Text(
                        DateLabels.weekdayShort(
                          DateTime(2024, 1, i + 1), // 2024-01-01 是周一
                        ),
                        style: TextStyle(
                          fontSize: 10.5,
                          height: 1.2,
                          fontWeight: FontWeight.w500,
                          color: palette.textTertiary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            for (int row = 0; row < rows; row++)
              Row(
                children: <Widget>[
                  for (int col = 0; col < 7; col++)
                    Expanded(
                      child: _buildCell(
                        context: context,
                        dayNumber: row * 7 + col - offset + 1,
                        daysInMonth: daysInMonth,
                        palette: palette,
                        scheme: scheme,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCell({
    required BuildContext context,
    required int dayNumber,
    required int daysInMonth,
    required AppPalette palette,
    required ColorScheme scheme,
  }) {
    // 月初之前的空位与月末之后的空位不画数字，但保留格子让对齐稳定
    if (dayNumber < 1 || dayNumber > daysInMonth) {
      return const SizedBox(height: 44);
    }
    final DateTime day = DateTime(month.year, month.month, dayNumber);
    final bool selected = DateUtils.isSameDay(day, selectedDay);
    final bool isToday = DateUtils.isSameDay(day, today);
    final bool dotted = hasPlans(day);

    final Color foreground = selected
        ? scheme.onPrimary
        : (isToday ? scheme.primary : palette.textSecondary);

    return Semantics(
      button: true,
      selected: selected,
      label: DateLabels.monthDayWithWeekday(day),
      child: InkWell(
        onTap: () => onSelect(day),
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 44,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? scheme.primary : Colors.transparent,
                  border: isToday && !selected
                      ? Border.all(
                          color: scheme.primary.withValues(alpha: 0.5),
                        )
                      : null,
                ),
                child: Text(
                  '$dayNumber',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.1,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: foreground,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  color: dotted
                      ? (selected ? scheme.onPrimary : palette.textTertiary)
                      : Colors.transparent,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
