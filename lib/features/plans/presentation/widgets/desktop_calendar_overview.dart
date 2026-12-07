import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';

const _weekHead = ['一', '二', '三', '四', '五', '六', '日'];

DateTime _dayKey(DateTime date) {
  final local = date.toLocal();
  return DateTime(local.year, local.month, local.day);
}

Map<DateTime, List<PlanEntry>> _indexDays(Iterable<PlanEntry> plans) {
  final map = <DateTime, List<PlanEntry>>{};
  for (final plan in plans) {
    (map[_dayKey(plan.at)] ??= <PlanEntry>[]).add(plan);
  }
  for (final day in map.values) {
    day.sort((a, b) {
      final result = a.at.compareTo(b.at);
      return result == 0 ? a.title.compareTo(b.title) : result;
    });
  }
  return map;
}

/// Monday-first month / multi-week calendar. Rows adapt to the viewport:
/// short windows keep labels readable and scroll, taller ones reveal more plans.
class DesktopMonthBoard extends StatelessWidget {
  const DesktopMonthBoard({
    super.key,
    required this.date,
    required this.today,
    required this.plans,
    required this.onDate,
    required this.onPlan,
    this.onReschedule,
    this.weeks,
    this.onOverflow,
    this.onCreate,
  }) : assert(weeks == null || (weeks >= 1 && weeks <= 6));

  final DateTime date;
  final DateTime today;
  final List<PlanEntry> plans;
  final ValueChanged<DateTime> onDate;
  final ValueChanged<PlanEntry> onPlan;

  /// When set, show this many weeks from the selected week's Monday.
  final int? weeks;
  final ValueChanged<DateTime>? onOverflow;
  final ValueChanged<DateTime>? onCreate;

  /// Target contains the new local date and the original local time.
  final void Function(PlanEntry, DateTime)? onReschedule;

  @override
  Widget build(BuildContext context) {
    final byDay = _indexDays(plans);
    final first = DateTime(date.year, date.month, weeks == null ? 1 : date.day);
    final offset = first.weekday - DateTime.monday;
    final firstDay = first.day - offset;
    final rows =
        weeks ??
        ((offset + DateUtils.getDaysInMonth(date.year, date.month)) / 7).ceil();
    final palette = AppPalette.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: palette.card,
      child: LayoutBuilder(
        builder: (_, bounds) {
          final viewportWidth = bounds.hasBoundedWidth
              ? bounds.maxWidth
              : 780.0;
          final width = viewportWidth.clamp(294.0, double.infinity);
          final compact = width / 7 < 74;
          final weekdayHeight = scaler.scale(12) + 20;
          final dayHeaderHeight = scaler.scale(14) + 12;
          final eventFont = compact ? 10.5 : 12.0;
          final eventHeight = scaler.scale(eventFont) + 6;
          final moreHeight = scaler.scale(11) + 7;
          final rowsHeight = bounds.hasBoundedHeight
              ? (bounds.maxHeight - weekdayHeight).clamp(0.0, double.infinity)
              : rows * 104.0;
          final minCellHeight =
              dayHeaderHeight +
              moreHeight +
              7 +
              (compact ? 1 : 2) * eventHeight;
          final rowHeight = (rowsHeight / rows).clamp(
            minCellHeight,
            double.infinity,
          );
          final dateKey = _dayKey(date);
          final todayKey = _dayKey(today);
          final header = ColoredBox(
            color: palette.cardSubtle,
            child: SizedBox(
              height: weekdayHeight,
              child: Row(
                children: [
                  for (var i = 0; i < _weekHead.length; i++)
                    Expanded(
                      child: Center(
                        child: Text(
                          '周${_weekHead[i]}',
                          maxLines: 1,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: i >= 5
                                    ? palette.textTertiary
                                    : palette.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
          final grid = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var week = 0; week < rows; week++)
                Row(
                  children: [
                    for (var weekday = 0; weekday < 7; weekday++)
                      Expanded(
                        child: _MonthCell(
                          key: ValueKey(
                            'month-${date.year}-${date.month}-$week-$weekday',
                          ),
                          day: DateTime(
                            date.year,
                            date.month,
                            firstDay + week * 7 + weekday,
                          ),
                          month: weeks == null ? date.month : null,
                          selected: dateKey,
                          today: todayKey,
                          byDay: byDay,
                          lastColumn: weekday == 6,
                          weekend: weekday >= 5,
                          height: rowHeight,
                          dayHeaderHeight: dayHeaderHeight,
                          eventHeight: eventHeight,
                          eventFont: eventFont,
                          moreHeight: moreHeight,
                          compact: compact,
                          onDate: onDate,
                          onOverflow: onOverflow ?? onDate,
                          onCreate: onCreate,
                          onPlan: onPlan,
                          onReschedule: onReschedule,
                        ),
                      ),
                  ],
                ),
            ],
          );
          if (bounds.hasBoundedHeight && bounds.maxHeight < weekdayHeight + 2) {
            return const SizedBox.shrink();
          }
          final board = Column(
            mainAxisSize: bounds.hasBoundedHeight
                ? MainAxisSize.max
                : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              if (bounds.hasBoundedHeight)
                Expanded(
                  child: SingleChildScrollView(
                    key: PageStorageKey('month-grid-${weeks ?? 'full'}'),
                    child: grid,
                  ),
                )
              else
                grid,
            ],
          );
          if (viewportWidth >= width && bounds.hasBoundedWidth) return board;
          final sized = SizedBox(
            width: width,
            height: bounds.hasBoundedHeight ? bounds.maxHeight : null,
            child: board,
          );
          if (!bounds.hasBoundedWidth) return sized;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(right: BorderSide(color: scheme.outlineVariant)),
              ),
              child: sized,
            ),
          );
        },
      ),
    );
  }
}

class _MonthCell extends StatelessWidget {
  const _MonthCell({
    super.key,
    required this.day,
    required this.month,
    required this.selected,
    required this.today,
    required this.byDay,
    required this.lastColumn,
    required this.weekend,
    required this.height,
    required this.dayHeaderHeight,
    required this.eventHeight,
    required this.eventFont,
    required this.moreHeight,
    required this.compact,
    required this.onDate,
    required this.onOverflow,
    required this.onPlan,
    this.onCreate,
    this.onReschedule,
  });

  final DateTime day;
  final int? month;
  final DateTime selected;
  final DateTime today;
  final Map<DateTime, List<PlanEntry>> byDay;
  final bool lastColumn;
  final bool weekend;
  final double height;
  final double dayHeaderHeight;
  final double eventHeight;
  final double eventFont;
  final double moreHeight;
  final bool compact;
  final ValueChanged<DateTime> onDate;
  final ValueChanged<DateTime> onOverflow;
  final ValueChanged<DateTime>? onCreate;
  final ValueChanged<PlanEntry> onPlan;
  final void Function(PlanEntry, DateTime)? onReschedule;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final focused = day == selected;
    final current = day == today;
    final muted = month != null && day.month != month;
    final entries = byDay[day] ?? const <PlanEntry>[];
    final padding = compact ? 4.0 : 7.0;
    final available = height - dayHeaderHeight - 7;
    final slot = eventHeight;
    final maxRows = compact ? 4 : 8;
    final full = (available / slot).floor().clamp(0, maxRows);
    final shown = (available - moreHeight) ~/ slot;
    final visibleCount = entries.length <= full
        ? entries.length
        : shown.clamp(0, maxRows);
    final remaining = entries.length - visibleCount;
    // At a month boundary the multi-week board needs explicit local dates.
    final boundary = month == null && day.day == 1 && !compact;
    final visibleDate = boundary ? '${day.month}/1' : '${day.day}';
    final dateColor = focused
        ? scheme.onPrimary
        : current
        ? scheme.primary
        : muted
        ? palette.textTertiary
        : palette.textPrimary;

    Widget cell(bool hoverDrop) => DecoratedBox(
      decoration: BoxDecoration(
        color: hoverDrop
            ? scheme.primaryContainer
            : focused
            ? scheme.primary.withValues(alpha: 0.075)
            : muted
            ? palette.cardSubtle.withValues(alpha: 0.60)
            : weekend
            ? palette.cardSubtle.withValues(alpha: 0.28)
            : null,
        border: Border(
          top: BorderSide(color: palette.border),
          right: lastColumn
              ? BorderSide.none
              : BorderSide(color: palette.border),
        ),
      ),
      child: InkWell(
        onTap: () => onDate(day),
        hoverColor: scheme.primary.withValues(alpha: 0.045),
        child: SizedBox(
          height: height,
          child: Padding(
            padding: EdgeInsets.fromLTRB(padding, 3, padding, 3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: dayHeaderHeight,
                  child: Row(
                    children: [
                      Flexible(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: focused ? scheme.primary : null,
                            border: current && !focused
                                ? Border.all(
                                    color: scheme.primary.withValues(
                                      alpha: 0.65,
                                    ),
                                  )
                                : null,
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: compact ? 5 : 7,
                              vertical: 3,
                            ),
                            child: Text(
                              visibleDate,
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              semanticsLabel:
                                  '${day.month}月${day.day}日${current ? '，今天' : ''}',
                              style: TextStyle(
                                color: dateColor,
                                fontSize: compact ? 11.5 : 13,
                                fontWeight: focused || current
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (focused && onCreate != null && !compact) ...[
                        const Spacer(),
                        Tooltip(
                          message: '新建当天计划',
                          child: InkWell(
                            key: const ValueKey('calendar-month-quick-add'),
                            onTap: () => onCreate!(day),
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(
                              width: 23,
                              height: 23,
                              child: Icon(
                                Icons.add_rounded,
                                color: scheme.primary,
                                size: 17,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                for (final plan in entries.take(visibleCount))
                  _MonthPlan(
                    plan: plan,
                    height: eventHeight,
                    fontSize: eventFont,
                    compact: compact,
                    onPlan: onPlan,
                    draggable: onReschedule != null,
                  ),
                if (remaining > 0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: InkWell(
                      onTap: () => onOverflow(day),
                      borderRadius: BorderRadius.circular(5),
                      child: SizedBox(
                        height: moreHeight,
                        child: Align(
                          widthFactor: 1,
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: Text(
                              '+$remaining',
                              maxLines: 1,
                              semanticsLabel: '另有 $remaining 项，查看当天全部计划',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (focused &&
                    entries.isEmpty &&
                    onCreate != null &&
                    !compact &&
                    height > 100)
                  Padding(
                    padding: const EdgeInsets.only(top: 5, left: 3),
                    child: Text(
                      '暂无计划',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: palette.textSecondary),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    final reschedule = onReschedule;
    if (reschedule == null) return cell(false);
    return DragTarget<PlanEntry>(
      onWillAcceptWithDetails: (details) => _dayKey(details.data.at) != day,
      onAcceptWithDetails: (details) {
        final original = details.data.at.toLocal();
        reschedule(
          details.data,
          DateTime(
            day.year,
            day.month,
            day.day,
            original.hour,
            original.minute,
            original.second,
            original.millisecond,
            original.microsecond,
          ),
        );
      },
      builder: (context, candidates, rejected) => cell(candidates.isNotEmpty),
    );
  }
}

class _MonthPlan extends StatelessWidget {
  const _MonthPlan({
    required this.plan,
    required this.height,
    required this.fontSize,
    required this.compact,
    required this.onPlan,
    required this.draggable,
  });
  final PlanEntry plan;
  final double height;
  final double fontSize;
  final bool compact;
  final ValueChanged<PlanEntry> onPlan;
  final bool draggable;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = palette.quadrantColor(plan.quadrant.paletteIndex);
    final background = palette.quadrantBackground(plan.quadrant.paletteIndex);
    final abandoned = plan.status == PlanStatus.abandoned;
    final deadline = plan.deadline?.toLocal();
    final marker = abandoned
        ? Icons.block_outlined
        : plan.isDone
        ? Icons.check_rounded
        : plan.schedule == PlanSchedule.daily
        ? Icons.repeat_rounded
        : plan.schedule == PlanSchedule.deadline
        ? Icons.flag_outlined
        : null;
    final stateLabel = switch (plan.status) {
      PlanStatus.pending => '未完成',
      PlanStatus.completed => '已完成',
      PlanStatus.abandoned => '已放弃',
    };
    String two(int value) => value.toString().padLeft(2, '0');
    final typeLabel = switch (plan.schedule) {
      PlanSchedule.single => '',
      PlanSchedule.daily => ' · 每日重复',
      PlanSchedule.deadline =>
        deadline == null
            ? ''
            : ' · 截止 ${deadline.month}/${deadline.day} ${two(deadline.hour)}:${two(deadline.minute)}',
    };
    Widget chip() => SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: abandoned ? palette.cardSubtle : background,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Padding(
            padding: EdgeInsets.only(left: compact ? 3 : 5, right: 3),
            child: Row(
              children: [
                if (marker != null) ...[
                  Icon(
                    marker,
                    size: compact ? 9 : 11,
                    color: abandoned ? palette.textSecondary : accent,
                  ),
                  const SizedBox(width: 3),
                ] else if (!compact) ...[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                    child: const SizedBox(width: 3, height: 9),
                  ),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: Text(
                    plan.title,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: fontSize,
                      color: plan.isDone || abandoned
                          ? palette.textSecondary
                          : palette.textPrimary,
                      decoration: plan.isDone || abandoned
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final tap = Tooltip(
      message: "${plan.title} · $stateLabel$typeLabel",
      child: InkWell(
        onTap: () => onPlan(plan),
        borderRadius: BorderRadius.circular(4),
        child: chip(),
      ),
    );
    if (!draggable) return tap;
    return Draggable<PlanEntry>(
      data: plan,
      maxSimultaneousDrags: 1,
      feedback: Material(
        type: MaterialType.transparency,
        child: SizedBox(width: 185, child: chip()),
      ),
      childWhenDragging: Opacity(opacity: 0.32, child: tap),
      child: tap,
    );
  }
}

/// Twelve mini-months; wide/tall windows reveal more of the year at once.
class DesktopYearBoard extends StatelessWidget {
  const DesktopYearBoard({
    super.key,
    required this.date,
    required this.today,
    required this.plans,
    required this.onDate,
    required this.onPlan,
  });

  final DateTime date;
  final DateTime today;
  final List<PlanEntry> plans;
  final ValueChanged<DateTime> onDate;
  final ValueChanged<PlanEntry> onPlan;

  @override
  Widget build(BuildContext context) {
    final byDay = _indexDays(
      plans.where(
        (plan) =>
            plan.at.toLocal().year == date.year &&
            plan.status != PlanStatus.abandoned,
      ),
    );
    final count = byDay.values.fold(0, (total, list) => total + list.length);
    final palette = AppPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final text = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : 780.0;
        final inset = width < 430 ? 8.0 : 14.0;
        final usable = (width - inset * 2).clamp(0.0, double.infinity);
        final columns = switch (usable) {
          >= 1000 => 4,
          >= 690 => 3,
          >= 419 => 2,
          _ => 1,
        };
        final spacing = width < 620 ? 8.0 : 12.0;
        final tileWidth = (usable - (columns - 1) * spacing) / columns;
        final rows = (12 / columns).ceil();
        final titleHeight = scaler.scale(13) + 11;
        final headingHeight = scaler.scale(10) + 7;
        final visibleHeight = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : 555.0;
        final available =
            (visibleHeight - inset * 2 - 50 - (rows - 1) * spacing) / rows -
            titleHeight -
            headingHeight -
            16;
        final cellHeight = (available / 6).clamp(
          scaler.scale(11) + 6,
          (scaler.scale(11) + 17).clamp(28.0, double.infinity),
        );
        final summary = count == 0
            ? '全年暂无计划'
            : '$count 项计划 · ${byDay.length} 天有安排';
        return ColoredBox(
          color: palette.cardSubtle.withValues(alpha: 0.60),
          child: SingleChildScrollView(
            padding: EdgeInsets.all(inset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      summary,
                      key: const ValueKey('calendar-year-summary'),
                      style: text.labelMedium?.copyWith(
                        color: palette.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (count > 0)
                      for (final item in [1, 3, 5])
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(
                                  alpha: _intensity(item),
                                ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              item == 1
                                  ? '1–2 项'
                                  : item == 3
                                  ? '3–4 项'
                                  : '5 项以上',
                              style: text.labelSmall?.copyWith(
                                color: palette.textSecondary,
                              ),
                            ),
                          ],
                        ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (int month = 1; month <= 12; month++)
                      SizedBox(
                        width: tileWidth,
                        child: _YearMonth(
                          key: ValueKey('year-month-${date.year}-$month'),
                          year: date.year,
                          month: month,
                          date: _dayKey(date),
                          today: _dayKey(today),
                          byDay: byDay,
                          onDate: onDate,
                          titleHeight: titleHeight,
                          headingHeight: headingHeight,
                          cellHeight: cellHeight,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

double _intensity(int count) => count >= 5
    ? 0.33
    : count >= 3
    ? 0.23
    : 0.13;

class _YearMonth extends StatelessWidget {
  const _YearMonth({
    super.key,
    required this.year,
    required this.month,
    required this.date,
    required this.today,
    required this.byDay,
    required this.onDate,
    required this.titleHeight,
    required this.headingHeight,
    required this.cellHeight,
  });
  final int year;
  final int month;
  final DateTime date;
  final DateTime today;
  final Map<DateTime, List<PlanEntry>> byDay;
  final ValueChanged<DateTime> onDate;
  final double titleHeight;
  final double headingHeight;
  final double cellHeight;

  @override
  Widget build(BuildContext context) {
    final first = DateTime(year, month);
    final offset = first.weekday - DateTime.monday;
    final totalDays = DateUtils.getDaysInMonth(year, month);
    final palette = AppPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final selectedMonth = date.year == year && date.month == month;
    final monthCount = List.generate(
      totalDays,
      (index) => byDay[DateTime(year, month, index + 1)]?.length ?? 0,
    ).fold<int>(0, (sum, value) => sum + value);
    return Material(
      color: palette.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selectedMonth
              ? scheme.primary.withValues(alpha: 0.32)
              : palette.border,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(7, 5, 7, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: titleHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$month 月',
                        maxLines: 1,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: selectedMonth
                              ? scheme.primary
                              : palette.textPrimary,
                        ),
                      ),
                    ),
                    if (monthCount > 0)
                      Text(
                        '$monthCount 项',
                        style: Theme.of(context).textTheme.labelSmall
                            ?.copyWith(color: palette.textSecondary),
                      ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: headingHeight,
              child: Row(
                children: [
                  for (var i = 0; i < _weekHead.length; i++)
                    Expanded(
                      child: Center(
                        child: Text(
                          _weekHead[i],
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: i >= 5
                                    ? palette.textTertiary
                                    : palette.textSecondary,
                                fontSize: 10,
                              ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            for (var week = 0; week < 6; week++)
              Row(
                children: [
                  for (var weekday = 0; weekday < 7; weekday++)
                    Expanded(
                      child: _dayCell(
                        context,
                        1 + week * 7 + weekday - offset,
                        totalDays,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _dayCell(BuildContext context, int number, int totalDays) {
    if (number < 1 || number > totalDays) return SizedBox(height: cellHeight);
    final day = DateTime(year, month, number);
    final count = byDay[day]?.length ?? 0;
    final selected = day == date;
    final current = day == today;
    final scheme = Theme.of(context).colorScheme;
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.all(1),
      child: Tooltip(
        message: '$month 月 $number 日 · $count 项',
        child: Semantics(
          selected: selected,
          child: InkWell(
            key: ValueKey('year-$year-$month-$number'),
            onTap: () => onDate(day),
            hoverColor: scheme.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(4),
            child: Ink(
              height: cellHeight - 2,
              decoration: BoxDecoration(
                color: selected
                    ? scheme.primary
                    : count == 0
                    ? null
                    : scheme.primary.withValues(alpha: _intensity(count)),
                borderRadius: BorderRadius.circular(4),
                border: current && !selected
                    ? Border.all(color: scheme.primary)
                    : null,
              ),
              child: Center(
                child: Text(
                  '$number',
                  style: TextStyle(
                    color: selected
                        ? scheme.onPrimary
                        : current
                        ? scheme.primary
                        : palette.textPrimary,
                    fontWeight: selected || current || count >= 3
                        ? FontWeight.w700
                        : FontWeight.w400,
                    fontSize: 11,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
