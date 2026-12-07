import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_motion.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/models/plan_entry.dart';

/// 完整月历，格子里直接显示当天的安排。
///
/// 与 V1.0.0 的 [MonthCalendar] 的区别：那时候格子里只有一个「有安排」的
/// 小圆点，用户必须点进某天才知道要做什么。这里把安排本身画出来：
/// - 宽屏（平板 / 桌面）：显示「时间 + 标题」的任务条，最多两条，余下显示
///   「还有 N 项」；
/// - 窄屏（手机）：七列只剩 ~46dp，文字必然被截成两个字，于是退化成
///   彩色短条 + 数量角标——仍然一眼能看出「这天有几件事、什么性质」，
///   具体内容点一下就在下方列表里。
///
/// 交互：
/// - 点某天 → 选中并切下方列表；
/// - 点任务条 → 直接打开编辑（不必先进日期详情）；
/// - 长按任务条拖到别的日子 → 改期（重复任务由调用方二次确认）；
/// - 长按空白格子 → 在那天新建。
class PlanMonthView extends StatelessWidget {
  const PlanMonthView({
    super.key,
    required this.month,
    required this.selectedDay,
    required this.today,
    required this.plansOnDay,
    required this.onSelect,
    required this.onPlanTap,
    required this.onPlanDropped,
    required this.onMonthChange,
    this.onCreateAt,
    this.colorOf,
    this.fillHeight = false,
    this.showTitles = false,
  });

  final DateTime month;
  final DateTime selectedDay;
  final DateTime today;

  /// 取某一天的计划（已排序，不含归档）
  final List<PlanEntry> Function(DateTime day) plansOnDay;

  final ValueChanged<DateTime> onSelect;
  final ValueChanged<PlanEntry> onPlanTap;

  /// 任务被拖到某一天
  final void Function(PlanEntry plan, DateTime day) onPlanDropped;

  /// -1 上个月，+1 下个月
  final ValueChanged<int> onMonthChange;

  /// 长按空白处新建
  final ValueChanged<DateTime>? onCreateAt;

  /// 任务条取色：有计划标签就用标签色，没有标签回落到象限色。
  ///
  /// 标签是「这件事属于什么」最直接的表达，日历上按标签着色，
  /// 用户扫一眼就知道哪天在工作中、哪天在阅读。
  final Color Function(PlanEntry plan)? colorOf;

  /// 撑满父级给的高度（全屏日历页用）。
  ///
  /// 嵌在计划页里时高度由行数决定，全屏时则应把整屏分给网格：
  /// 行高跟着变大，一格能放下当天更多安排。
  final bool fillHeight;

  /// 窄屏格子里也显示计划标题（省略号收尾），不再只是纯色条。
  final bool showTitles;

  @override
  Widget build(BuildContext context) {
    final DateTime first = DateTime(month.year, month.month);
    final int offset = first.weekday - 1; // 周一为 0
    final int daysInMonth = DateUtils.getDaysInMonth(month.year, month.month);
    final int rows = ((offset + daysInMonth) / 7).ceil();

    final Widget grid = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // 每格实际宽度决定要不要显示文字：< 68dp 时文字必然挤成一团
        final double cellWidth = (constraints.maxWidth - 12) / 7;
        final bool compact = cellWidth < 68;
        // 全屏时把可用高度按行均分，格子高一些才放得下当天更多安排
        final bool canFill =
            fillHeight &&
            constraints.hasBoundedHeight &&
            constraints.maxHeight.isFinite &&
            constraints.maxHeight > 200;
        final double cellHeight = canFill
            ? ((constraints.maxHeight - 34) / rows).floorToDouble().clamp(
                54.0,
                180.0,
              )
            : (compact ? 58 : 78);
        return Column(
          children: <Widget>[
            _WeekdayHeader(palette: AppPalette.of(context)),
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
                        compact: compact,
                        height: cellHeight,
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    );

    if (fillHeight) {
      // 全屏页自己就是一块空白，再套一层卡片边框只会浪费一圈边距
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: grid,
      );
    }
    return AppCard(
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 10),
      showShadow: false,
      child: grid,
    );
  }

  Widget _buildCell({
    required BuildContext context,
    required int dayNumber,
    required int daysInMonth,
    required bool compact,
    required double height,
  }) {
    if (dayNumber < 1 || dayNumber > daysInMonth) {
      return SizedBox(height: height);
    }
    final DateTime day = DateTime(month.year, month.month, dayNumber);
    final bool selected = DateUtils.isSameDay(day, selectedDay);
    final bool isToday = DateUtils.isSameDay(day, today);
    final List<PlanEntry> plans = plansOnDay(day);

    final Widget cell = _DayCell(
      day: day,
      dayNumber: dayNumber,
      plans: plans,
      selected: selected,
      isToday: isToday,
      compact: compact,
      showTitle: showTitles,
      gridLines: fillHeight,
      height: height,
      onTap: () => onSelect(day),
      onLongPress: onCreateAt == null ? null : () => onCreateAt!(day),
      onPlanTap: onPlanTap,
      colorOf: colorOf,
    );

    // 拖放目标：任务条拖进来就把日期改成这一天
    return DragTarget<PlanEntry>(
      onWillAcceptWithDetails: (DragTargetDetails<PlanEntry> details) {
        return !DateUtils.isSameDay(details.data.at, day);
      },
      onAcceptWithDetails: (DragTargetDetails<PlanEntry> details) {
        onPlanDropped(details.data, day);
      },
      builder:
          (
            BuildContext context,
            List<PlanEntry?> candidates,
            List<dynamic> rejected,
          ) {
            final bool hovering = candidates.isNotEmpty;
            return AnimatedContainer(
              duration: AppMotion.of(context, AppMotion.quick),
              margin: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                color: hovering
                    ? Theme.of(context).colorScheme.primary
                          .withValues(alpha: 0.10)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: cell,
            );
          },
    );
  }
}

class _WeekdayHeader extends StatelessWidget {
  const _WeekdayHeader({required this.palette});

  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (int i = 0; i < 7; i++)
          Expanded(
            child: Center(
              child: Text(
                DateLabels.weekdayShort(DateTime(2024, 1, i + 1)),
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
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.dayNumber,
    required this.plans,
    required this.selected,
    required this.isToday,
    required this.compact,
    required this.height,
    this.showTitle = false,
    this.gridLines = false,
    required this.onTap,
    required this.onPlanTap,
    this.onLongPress,
    this.colorOf,
  });

  final DateTime day;
  final int dayNumber;
  final List<PlanEntry> plans;
  final bool selected;
  final bool isToday;
  final bool compact;
  final double height;

  /// 窄屏格子里也显示标题（全屏日历用），放不下就省略号
  final bool showTitle;

  /// 给格子描一圈细线。
  ///
  /// 计划页里日历是张卡片，格子靠留白分隔就够；全屏后一片同色背景，
  /// 没有线就分不清哪一格是哪一天。
  final bool gridLines;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<PlanEntry> onPlanTap;
  final Color Function(PlanEntry plan)? colorOf;

  /// 已完成的计划统一压淡，剩下的按标签色 / 象限色
  Color _colorOf(BuildContext context, PlanEntry plan) {
    if (plan.isDone) {
      return AppPalette.of(context).textTertiary.withValues(alpha: 0.5);
    }
    return colorOf?.call(plan) ??
        AppPalette.of(context).planColor(plan.quadrant);
  }

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    final Color foreground = selected
        ? scheme.onPrimary
        : (isToday ? scheme.primary : palette.textSecondary);

    // 条数按格子实际高度算：全屏格子高了就多放几条，放不下再收成「还有 N 项」。
    // rowHeight 要把每条的上下间距一起算进去，只按文字高度算会溢出。
    final double rowHeight = compact ? (showTitle ? 16 : 6) : 19;
    final int maxVisible = ((height - 32) / rowHeight).floor().clamp(2, 8);
    final int shown = plans.length > maxVisible ? maxVisible : plans.length;
    final int hidden = plans.length - shown;

    return Semantics(
      button: true,
      selected: selected,
      label: '${DateLabels.monthDayWithWeekday(day)}，${plans.length} 项计划',
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: height,
          padding: const EdgeInsets.fromLTRB(2, 3, 2, 2),
          decoration: BoxDecoration(
            // 选中只靠日期圆点表示：整格铺色在满屏的一格里会拉成一根柱子
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: isToday && !selected
                ? Border.all(color: scheme.primary.withValues(alpha: 0.35))
                : gridLines
                ? Border.all(color: palette.border.withValues(alpha: 0.55))
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? scheme.primary : Colors.transparent,
                  ),
                  child: Text(
                    '$dayNumber',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.1,
                      fontWeight: selected || isToday
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: foreground,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              if (compact)
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: <Widget>[
                      for (int i = 0; i < shown; i++)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: 2,
                            left: 2,
                            right: 2,
                          ),
                          child: _MiniBar(
                            plan: plans[i],
                            color: _colorOf(context, plans[i]),
                            title: showTitle ? plans[i].title : null,
                          ),
                        ),
                      if (hidden > 0)
                        Text(
                          '+$hidden',
                          style: TextStyle(
                            fontSize: 8.5,
                            height: 1,
                            color: palette.textTertiary,
                          ),
                        ),
                    ],
                  ),
                )
              else
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (int i = 0; i < shown; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: _PlanChip(
                            plan: plans[i],
                            color: _colorOf(context, plans[i]),
                            onTap: () => onPlanTap(plans[i]),
                          ),
                        ),
                      if (hidden > 0)
                        Padding(
                          padding: const EdgeInsets.only(left: 3, top: 1),
                          child: Text(
                            '还有 $hidden 项',
                            style: TextStyle(
                              fontSize: 9,
                              height: 1.1,
                              color: palette.textTertiary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 窄屏用的小色条：只表达「有安排 + 什么性质」，不硬塞文字。
///
/// 全屏日历格子里宽高都够一点，可以带一行标题（[title]），
/// 放不下就省略号——总比只剩一根色条更有用。
class _MiniBar extends StatelessWidget {
  const _MiniBar({required this.plan, required this.color, this.title});

  final PlanEntry plan;
  final Color color;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return LongPressDraggable<PlanEntry>(
      data: plan,
      feedback: Material(
        color: Colors.transparent,
        child: _DragGhost(plan: plan),
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: _bar(context)),
      child: _bar(context),
    );
  }

  Widget _bar(BuildContext context) {
    final String? text = title;
    if (text == null) {
      return Container(
        height: 3,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      );
    }
    return Container(
      height: 13,
      padding: const EdgeInsets.only(left: 3),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: color.withValues(alpha: plan.isDone ? 0.06 : 0.12),
        borderRadius: BorderRadius.circular(3),
        border: Border(left: BorderSide(color: color, width: 2)),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 8.5,
          height: 1.1,
          color: AppPalette.of(context).textPrimary,
          decoration: plan.isDone ? TextDecoration.lineThrough : null,
        ),
      ),
    );
  }
}

/// 宽屏用的任务条：时间 + 标题
class _PlanChip extends StatelessWidget {
  const _PlanChip({
    required this.plan,
    required this.color,
    required this.onTap,
  });

  final PlanEntry plan;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final String time = plan.allDay
        ? '全天'
        : '${plan.at.hour.toString().padLeft(2, '0')}:'
              '${plan.at.minute.toString().padLeft(2, '0')}';

    final Widget chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: plan.isDone ? 0.06 : 0.12),
        borderRadius: BorderRadius.circular(4),
        border: Border(left: BorderSide(color: color, width: 2)),
      ),
      child: Row(
        children: <Widget>[
          Text(
            time,
            style: TextStyle(
              fontSize: 8.5,
              height: 1.1,
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 3),
          Expanded(
            child: Text(
              plan.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9,
                height: 1.1,
                color: palette.textPrimary,
                decoration: plan.isDone ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
        ],
      ),
    );

    return LongPressDraggable<PlanEntry>(
      data: plan,
      feedback: Material(
        color: Colors.transparent,
        child: _DragGhost(plan: plan),
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: chip),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: chip,
      ),
    );
  }
}

/// 拖动时跟手的浮层
class _DragGhost extends StatelessWidget {
  const _DragGhost({required this.plan});

  final PlanEntry plan;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.primary,
      borderRadius: BorderRadius.circular(8),
      elevation: 6,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          plan.title,
          style: TextStyle(color: scheme.onPrimary, fontSize: 12),
        ),
      ),
    );
  }
}
