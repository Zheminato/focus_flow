import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_motion.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/utils/date_labels.dart';
import 'month_calendar.dart';
import 'week_date_strip.dart';

/// 计划页的日期选择区：一条月份栏，下面按展开状态给整月或一周。
///
/// 为什么要这条折叠月历：
/// - 只留一周日期条时，想跳到三周后必须先点进全屏日历、再返回，两步才走完
///   一次「换一天」；
/// - 整月常驻又太占地方，把当天的日程挤到屏幕外面。
///
/// 所以折中成「一条栏 + 按需展开」：栏上写着当前月，点一下摊开整月网格，
/// 格子底下的小圆点表示那天有计划。**它只管切换日期**，不画计划条、
/// 不做拖放——要看时间轴还是走全屏日历。
///
/// 选完一天立刻收起：这一步的目的就是换日期，换完就该看见当天的安排了。
class PlanDateSection extends StatelessWidget {
  const PlanDateSection({
    super.key,
    required this.month,
    required this.selectedDay,
    required this.today,
    required this.expanded,
    required this.hasPlans,
    required this.onSelect,
    required this.onToggle,
    required this.onMonthChange,
  });

  /// 月份栏上显示的月份（展开时是正在浏览的月，收起时是选中日所在月）
  final DateTime month;

  final DateTime selectedDay;
  final DateTime today;
  final bool expanded;

  /// 判断某天是否有计划：日期格下面打点用
  final bool Function(DateTime day) hasPlans;

  final ValueChanged<DateTime> onSelect;
  final VoidCallback onToggle;

  /// -1 上个月，+1 下个月（只翻看不改选中日期）
  final ValueChanged<int> onMonthChange;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            // 月份 + 箭头：整块都能点，展开 / 收起不用瞄准小图标
            InkWell(
              onTap: onToggle,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 8, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      DateLabels.monthTitle(month),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 18,
                      color: palette.textTertiary,
                    ),
                  ],
                ),
              ),
            ),
            if (expanded) ...<Widget>[
              _MonthArrow(
                icon: Icons.chevron_left_rounded,
                tooltip: copy.plansPrevMonth,
                onTap: () => onMonthChange(-1),
              ),
              _MonthArrow(
                icon: Icons.chevron_right_rounded,
                tooltip: copy.plansNextMonth,
                onTap: () => onMonthChange(1),
              ),
            ],
            const Spacer(),
            if (expanded)
              TextButton(
                onPressed: () => onSelect(today),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(44, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  copy.plansCalendarToday,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        // 收起时只有一周，展开时换成整月；两种形态互相替换，不叠着占高度
        AnimatedSize(
          duration: AppMotion.of(context, AppMotion.base),
          curve: AppMotion.standard,
          alignment: Alignment.topCenter,
          child: expanded
              ? MonthCalendar(
                  month: month,
                  selectedDay: selectedDay,
                  today: today,
                  hasPlans: hasPlans,
                  onSelect: onSelect,
                  onMonthChange: onMonthChange,
                )
              : WeekDateStrip(
                  selectedDay: selectedDay,
                  today: today,
                  onSelect: onSelect,
                  hasPlans: hasPlans,
                ),
        ),
      ],
    );
  }
}

/// 月份栏上的小翻页箭头：比 IconButton 默认尺寸小一圈，不撑高栏位
class _MonthArrow extends StatelessWidget {
  const _MonthArrow({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 20, color: palette.textSecondary),
        ),
      ),
    );
  }
}
