import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/utils/date_labels.dart';
import 'plan_summary_labels.dart';

/// A two-hour-slot calendar shared by the Windows week and three-day views.
class DesktopHourBoard extends StatefulWidget {
  const DesktopHourBoard({
    super.key,
    required this.date,
    required this.today,
    required this.week,
    required this.plans,
    required this.onDate,
    required this.onPlan,
    required this.onCreate,
    this.onReschedule,
    this.days,
  });

  final DateTime date;
  final DateTime today;
  final bool week;
  final int? days;
  final List<PlanEntry> plans;
  final ValueChanged<DateTime> onDate;
  final ValueChanged<PlanEntry> onPlan;
  final ValueChanged<DateTime> onCreate;
  final void Function(PlanEntry, DateTime)? onReschedule;

  @override
  State<DesktopHourBoard> createState() => _DesktopHourBoardState();
}

const _hourHeight = 58.0;
const _gridHours = 2;
const _captionHeight = 40.0;
const _labelHeight = 24.0;
const _timeSlotMinutes = _gridHours * 60;

const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

DateTime _day(DateTime d, [int offset = 0]) =>
    DateTime(d.year, d.month, d.day + offset);

class _DesktopHourBoardState extends State<DesktopHourBoard> {
  final _horizontal = ScrollController();
  late final ScrollController _vertical = ScrollController(
    initialScrollOffset: _startHour * _hourHeight,
  );

  int get _dayCount => widget.week ? 7 : (widget.days ?? 1).clamp(1, 7);
  late final Timer _clockTimer;
  double _lastHourHeight = _hourHeight;

  void _resizeScale(double hourHeight) {
    if ((hourHeight - _lastHourHeight).abs() < 0.25) return;
    final hour = _vertical.hasClients
        ? _vertical.offset / _lastHourHeight
        : _startHour.toDouble();
    _lastHourHeight = hourHeight;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _vertical.hasClients && _lastHourHeight == hourHeight) {
        _scrollToHour(hour);
      }
    });
  }

  void _scrollToHour(double hour) {
    if (!_vertical.hasClients) return;
    _vertical.jumpTo(
      (hour * _lastHourHeight).clamp(0.0, _vertical.position.maxScrollExtent),
    );
  }

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      final now = DateTime.now();
      final start = _day(
        widget.date,
        widget.week ? 1 - widget.date.weekday : 0,
      );
      if (!now.isBefore(start) && now.isBefore(_day(start, _dayCount))) {
        setState(() {});
      }
    });
  }

  int get _startHour {
    final start = _day(widget.date, widget.week ? 1 - widget.date.weekday : 0);
    final end = _day(start, _dayCount);
    var hour = 8;
    for (final plan in widget.plans) {
      final at = plan.at.toLocal();
      if (!at.isBefore(start) && at.isBefore(end)) {
        hour = math.min(hour, math.max(0, at.hour - 1));
      }
    }
    return (hour ~/ _gridHours) * _gridHours;
  }

  @override
  void didUpdateWidget(covariant DesktopHourBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final start = _day(widget.date, widget.week ? 1 - widget.date.weekday : 0);
    final oldStart = _day(
      oldWidget.date,
      oldWidget.week ? 1 - oldWidget.date.weekday : 0,
    );
    if (start != oldStart ||
        widget.week != oldWidget.week ||
        widget.days != oldWidget.days) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _vertical.hasClients) {
          _scrollToHour(_startHour.toDouble());
        }
      });
    }
  }

  @override
  void dispose() {
    _clockTimer.cancel();
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final start = _day(widget.date, widget.week ? 1 - widget.date.weekday : 0);
    final days = List.generate(_dayCount, (i) => _day(start, i));
    final byDay = <DateTime, List<PlanEntry>>{for (final d in days) d: []};
    for (final plan in widget.plans) {
      byDay[_day(plan.at.toLocal())]?.add(plan);
    }
    final colors = Theme.of(context).colorScheme;
    final palette = AppPalette.of(context);
    final now = DateTime.now();
    final currentMinute = now.hour * 60 + now.minute;
    final count = byDay.values.fold<int>(0, (sum, plans) => sum + plans.length);
    final canShowNow = days.any((day) => DateUtils.isSameDay(day, now));

    return LayoutBuilder(
      builder: (context, limits) {
        final viewportWidth = limits.hasBoundedWidth ? limits.maxWidth : 900.0;
        final timeWidth = viewportWidth < 760 ? 49.0 : 64.0;
        final minDay = viewportWidth < 760
            ? 102.0
            : viewportWidth < 1070
            ? 110.0
            : 126.0;

        final height = limits.hasBoundedHeight ? limits.maxHeight : 590.0;
        final headerHeight = viewportWidth < 760 ? 48.0 : 56.0;
        final caption = height >= 205;
        final toolbar = headerHeight + (caption ? _captionHeight : 0);
        final targetHours = days.length == 1
            ? 10.0
            : days.length <= 3
            ? 12.5
            : 15.0;
        final hourHeight = ((height - toolbar) / targetHours).clamp(32.0, 82.0);
        final minWidth = timeWidth + minDay * days.length;
        final width = math.max(viewportWidth, minWidth);
        final surplus = (width - minWidth) / days.length;
        final bodyHeight = 24 * hourHeight + _labelHeight;
        if (height < 110) {
          return const Center(child: Text('拉高窗口以查看时间轴'));
        }
        _resizeScale(hourHeight);
        return Material(
          color: palette.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: palette.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: viewportWidth,
            height: height,
            child: Column(
              children: [
                if (caption)
                  Material(
                    color: palette.cardSubtle,
                    child: SizedBox(
                      height: _captionHeight,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 10, right: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                count == 0 ? '这段时间还没有安排' : '$count 项安排',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(color: palette.textSecondary),
                              ),
                            ),
                            if (canShowNow)
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: '定位到当前时间',
                                icon: const Icon(
                                  Icons.my_location_outlined,
                                  size: 16,
                                ),
                                onPressed: () => _scrollToHour(
                                  math.max(0, now.hour - 3).toDouble(),
                                ),
                              ),
                            if (count == 0)
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                                icon: const Icon(Icons.add_rounded, size: 17),
                                label: const Text('添加计划'),
                                onPressed: () => widget.onCreate(
                                  DateTime(
                                    widget.date.year,
                                    widget.date.month,
                                    widget.date.day,
                                    9,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Scrollbar(
                    controller: _horizontal,
                    thumbVisibility: width > viewportWidth,
                    notificationPredicate: (notice) =>
                        notice.metrics.axis == Axis.horizontal,
                    child: SingleChildScrollView(
                      controller: _horizontal,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: width,
                        height: height - (caption ? _captionHeight : 0),
                        child: Padding(
                          padding: EdgeInsets.only(
                            bottom: width > viewportWidth ? 10 : 0,
                          ),
                          child: Column(
                            children: [
                              Material(
                                color: colors.surfaceContainerLow,
                                child: SizedBox(
                                  height: headerHeight,
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: timeWidth,
                                        child: Center(
                                          child: Icon(
                                            Icons.schedule_rounded,
                                            size: 17,
                                            color: palette.textTertiary,
                                            semanticLabel: '时间轴',
                                          ),
                                        ),
                                      ),
                                      for (final day in days)
                                        SizedBox(
                                          width: minDay + surplus,
                                          child: _Header(
                                            day: day,
                                            isToday: DateUtils.isSameDay(
                                              day,
                                              widget.today,
                                            ),
                                            selected: DateUtils.isSameDay(
                                              day,
                                              widget.date,
                                            ),
                                            select: () => widget.onDate(day),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Scrollbar(
                                  controller: _vertical,
                                  thumbVisibility:
                                      height < bodyHeight + toolbar,
                                  child: SingleChildScrollView(
                                    controller: _vertical,
                                    child: SizedBox(
                                      height: bodyHeight,
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          SizedBox(
                                            width: timeWidth,
                                            child: ColoredBox(
                                              color: colors.surfaceContainerLow,
                                              child: Stack(
                                                children: [
                                                  for (
                                                    var hour = 0;
                                                    hour < 24;
                                                    hour += _gridHours
                                                  )
                                                    Positioned(
                                                      top: hour * hourHeight,
                                                      height: _labelHeight,
                                                      left: 0,
                                                      right: 0,
                                                      child: Align(
                                                        alignment:
                                                            Alignment.topCenter,
                                                        child: Text(
                                                          '${hour.toString().padLeft(2, '0')}:00',
                                                          style: Theme.of(context)
                                                              .textTheme
                                                              .labelSmall
                                                              ?.copyWith(
                                                                color: palette
                                                                    .textSecondary,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w500,
                                                                fontFeatures:
                                                                    const [
                                                                      FontFeature.tabularFigures(),
                                                                    ],
                                                              ),
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          for (final day in days)
                                            SizedBox(
                                              width: minDay + surplus,
                                              child: _DayColumn(
                                                day: day,
                                                hourHeight: hourHeight,
                                                isToday: DateUtils.isSameDay(
                                                  day,
                                                  widget.today,
                                                ),
                                                selected: DateUtils.isSameDay(
                                                  day,
                                                  widget.date,
                                                ),
                                                currentMinute:
                                                    DateUtils.isSameDay(
                                                      day,
                                                      now,
                                                    )
                                                    ? currentMinute
                                                    : null,
                                                plans: byDay[day]!,
                                                openPlan: widget.onPlan,
                                                create: widget.onCreate,
                                                reschedule: widget.onReschedule,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.day,
    required this.isToday,
    required this.selected,
    required this.select,
  });

  final DateTime day;
  final bool isToday;
  final bool selected;
  final VoidCallback select;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = AppPalette.of(context);
    final label = '${_weekdays[day.weekday - 1]} ${day.month}/${day.day}';
    return Semantics(
      key: ValueKey('calendar-header-${day.toIso8601String()}'),
      label: isToday ? '$label，今天' : label,
      selected: selected,
      button: true,
      child: InkWell(
        onTap: select,
        hoverColor: colors.primary.withValues(alpha: 0.07),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? colors.primary.withValues(alpha: 0.09) : null,
            border: Border(
              left: BorderSide(color: palette.border),
              bottom: BorderSide(
                color: selected
                    ? colors.primary.withValues(alpha: 0.65)
                    : palette.border,
                width: selected ? 2 : 1,
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _weekdays[day.weekday - 1],
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${day.month}/${day.day}',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: isToday || selected
                            ? colors.primary
                            : palette.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (isToday) ...[
                      const SizedBox(width: 6),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          color: colors.primary.withValues(alpha: 0.11),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          child: Text(
                            '今天',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.primary,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.day,
    required this.hourHeight,
    required this.isToday,
    required this.selected,
    required this.currentMinute,
    required this.plans,
    required this.openPlan,
    required this.create,
    required this.reschedule,
  });

  final DateTime day;
  final double hourHeight;
  final bool isToday;
  final bool selected;
  final int? currentMinute;
  final List<PlanEntry> plans;
  final ValueChanged<PlanEntry> openPlan;
  final ValueChanged<DateTime> create;
  final void Function(PlanEntry, DateTime)? reschedule;

  DateTime _timeAt(double dy) {
    final quarters = (dy / (hourHeight / 4)).floor().clamp(0, 95);
    return DateTime(
      day.year,
      day.month,
      day.day,
      quarters ~/ 4,
      (quarters % 4) * 15,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final palette = AppPalette.of(context);
    Widget grid(bool hovered) => LayoutBuilder(
      builder: (context, limits) {
        final bodyHeight = hourHeight * 24;
        return Material(
          color: hovered
              ? Color.alphaBlend(
                  colors.primary.withValues(alpha: 0.09),
                  palette.card,
                )
              : palette.card,
          child: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: bodyHeight,
                child: GestureDetector(
                  key: ValueKey('calendar-slots-${day.toIso8601String()}'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) =>
                      create(_timeAt(details.localPosition.dy)),
                  child: CustomPaint(
                    painter: _GridPainter(
                      line: palette.border,
                      hourHeight: hourHeight,
                      tint: colors.primary.withValues(
                        alpha: selected ? 0.042 : 0.023,
                      ),
                      shade: selected || isToday,
                    ),
                  ),
                ),
              ),
              if (currentMinute case final minute?)
                Positioned(
                  top: (minute * hourHeight / 60 - 3.5).clamp(
                    0.0,
                    bodyHeight - 7,
                  ),
                  left: 1,
                  right: 0,
                  child: IgnorePointer(
                    child: Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: colors.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        Expanded(
                          child: Container(
                            height: 1.5,
                            color: colors.primary.withValues(alpha: 0.75),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ..._timeSlots(
                plans,
                limits.maxWidth,
                hourHeight,
                openPlan,
                reschedule != null,
              ),
            ],
          ),
        );
      },
    );

    if (reschedule == null) return grid(false);
    return DragTarget<PlanEntry>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (details) {
        final box = context.findRenderObject()! as RenderBox;
        final at = _timeAt(box.globalToLocal(details.offset).dy);
        if (at != details.data.at.toLocal()) {
          reschedule!(details.data, at);
        }
      },
      builder: (context, candidates, _) => grid(candidates.isNotEmpty),
    );
  }
}

/// Keep each task in its two-hour cell and order the rows by start time.
List<Widget> _timeSlots(
  List<PlanEntry> plans,
  double width,
  double hourHeight,
  ValueChanged<PlanEntry> openPlan,
  bool canDrag,
) {
  final buckets = <int, List<PlanEntry>>{};
  for (final plan in plans) {
    final at = plan.at.toLocal();
    final slot = (at.hour * 60 + at.minute) ~/ _timeSlotMinutes;
    (buckets[slot] ??= []).add(plan);
  }
  final slotHeight = hourHeight * _gridHours;
  return [
    for (final MapEntry(key: slot, value: entries) in buckets.entries)
      Positioned(
        key: ValueKey(
          'time-slot-' +
              entries.first.at.toLocal().toIso8601String().substring(0, 10) +
              '-$slot',
        ),
        top: slot * slotHeight,
        left: 0,
        right: 0,
        height: slotHeight,
        child: _TimeSlot(
          entries: entries..sort(_comparePlanTimes),
          width: width,
          openPlan: openPlan,
          canDrag: canDrag,
        ),
      ),
  ];
}

int _comparePlanTimes(PlanEntry a, PlanEntry b) {
  final time = a.at.compareTo(b.at);
  return time != 0 ? time : a.id.compareTo(b.id);
}

class _TimeSlot extends StatelessWidget {
  const _TimeSlot({
    required this.entries,
    required this.width,
    required this.openPlan,
    required this.canDrag,
  });

  final List<PlanEntry> entries;
  final double width;
  final ValueChanged<PlanEntry> openPlan;
  final bool canDrag;

  @override
  Widget build(BuildContext context) {
    final rowHeight = math.max(
      20.0,
      MediaQuery.textScalerOf(context).scale(12) + 7,
    );
    const gap = 2.0;
    return ClipRect(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 3),
        child: LayoutBuilder(
          builder: (context, bounds) {
            final capacity = ((bounds.maxHeight + gap) / (rowHeight + gap))
                .floor();
            final overflow = entries.length > capacity;
            final shown = overflow ? math.max(0, capacity - 1) : entries.length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final plan in entries.take(shown))
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: plan == entries[shown - 1] && !overflow ? 0 : gap,
                    ),
                    child: SizedBox(
                      height: rowHeight,
                      child: _Marker(
                        key: ValueKey('timeline-mark-' + plan.id),
                        plan: plan,

                        openPlan: openPlan,
                        canDrag: canDrag,
                        width: width - 8,
                      ),
                    ),
                  ),
                if (overflow && capacity > 0)
                  _TimeSlotOverflow(
                    entries: entries.skip(shown).toList(),
                    height: rowHeight,
                    openPlan: openPlan,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TimeSlotOverflow extends StatelessWidget {
  const _TimeSlotOverflow({
    required this.entries,
    required this.height,
    required this.openPlan,
  });

  final List<PlanEntry> entries;
  final double height;
  final ValueChanged<PlanEntry> openPlan;

  @override
  Widget build(BuildContext context) => PopupMenuButton<PlanEntry>(
    tooltip: '查看此时段其余任务',
    onSelected: openPlan,
    itemBuilder: (_) => [
      for (final plan in entries)
        PopupMenuItem<PlanEntry>(
          value: plan,
          child: Text(
            DateLabels.time(plan.at.toLocal()) + '  ' + plan.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ],
    child: SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.only(left: 5),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            '+${entries.length}',
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: Theme.of(context).colorScheme.primary),
          ),
        ),
      ),
    ),
  );
}

class _GridPainter extends CustomPainter {
  const _GridPainter({
    required this.line,
    required this.tint,
    required this.shade,
    required this.hourHeight,
  });

  final Color line;
  final Color tint;
  final bool shade;
  final double hourHeight;

  @override
  void paint(Canvas canvas, Size size) {
    if (shade) canvas.drawRect(Offset.zero & size, Paint()..color = tint);
    final strong = Paint()..color = line.withValues(alpha: 0.80);
    for (var h = 0; h <= 24; h += _gridHours) {
      final y = h * hourHeight;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), strong);
    }
    canvas.drawLine(Offset.zero, Offset(0, size.height), strong);
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      line != old.line ||
      tint != old.tint ||
      shade != old.shade ||
      hourHeight != old.hourHeight;
}

class _Marker extends StatelessWidget {
  const _Marker({
    super.key,
    required this.plan,
    required this.openPlan,

    required this.canDrag,
    required this.width,
  });

  final PlanEntry plan;
  final ValueChanged<PlanEntry> openPlan;

  final bool canDrag;
  final double width;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final inactive = plan.status != PlanStatus.pending;
    final status = planStatusHint(plan);
    final schedule = planScheduleHint(context, plan);
    final accent = inactive
        ? palette.textTertiary
        : palette.quadrantColor(plan.quadrant.paletteIndex);
    final displayTitle = plan.status == PlanStatus.abandoned
        ? '已放弃 · ${plan.title}'
        : schedule.isNotEmpty
        ? '${plan.title} · $schedule'
        : plan.title;
    final time = DateLabels.time(plan.at.toLocal());
    final text = [
      '$time  ${plan.title}',
      if (status.isNotEmpty) status,
      if (schedule.isNotEmpty) schedule,
    ].join(' · ');
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: palette.textPrimary,
      fontWeight: inactive ? FontWeight.w400 : FontWeight.w600,
      decoration: plan.isDone ? TextDecoration.lineThrough : null,
    );
    Widget badge() => DecoratedBox(
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          accent.withValues(alpha: inactive ? 0.07 : 0.14),
          palette.card,
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 66) {
              return Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              );
            }
            final stamp = Text(
              time,
              style: style?.copyWith(
                color: palette.textSecondary,
                fontSize: 11,
                decoration: TextDecoration.none,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            );
            return Row(
              children: [
                Container(
                  height: 9,
                  width: 2,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: stamp,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    final action = Tooltip(
      message: text,
      child: InkWell(
        onTap: () => openPlan(plan),
        borderRadius: BorderRadius.circular(6),
        child: badge(),
      ),
    );
    if (!canDrag) return action;
    return Draggable<PlanEntry>(
      data: plan,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedbackOffset: const Offset(1, 1),
      maxSimultaneousDrags: 1,
      feedback: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(6),
        elevation: 4,
        child: SizedBox(
          width: math.min(width, 260),
          height: _labelHeight,
          child: badge(),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.38, child: action),
      child: action,
    );
  }
}
