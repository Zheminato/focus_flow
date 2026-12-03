import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/app_card.dart';

/// 一周七天的时间轴。
///
/// 与月视图的分工：月视图回答「这个月哪天有事」，周视图回答
/// 「今天几点到几点在做什么」。因此这里画的是真正的时间轴：
/// - 每列一天，纵轴是小时，任务按时间落在对应位置，长度等于时长；
/// - 顶部单独一条「全天」区，全天任务不占时间轴（否则会把整列涂满）；
/// - 点任务直接编辑；长按拖到别的列 → 改日期，拖到别的小时 → 改时间；
///   拖任务块的底边 → 改时长（15 分钟一档）；
/// - 长按空白小时格 → 在那个时间点新建。
///
/// 时间轴只画「有内容的那一段」：默认 8:00–23:00，出现更早或更晚的任务
/// 时自动向前 / 向后扩展到覆盖它——固定 0–24 会有一半是空白，滚动很久
/// 才能找到自己的安排。
class PlanWeekView extends StatefulWidget {
  const PlanWeekView({
    super.key,
    required this.weekStart,
    required this.today,
    required this.selectedDay,
    required this.plansBetween,
    required this.onSelect,
    required this.onPlanTap,
    required this.onPlanDropped,
    required this.onPlanEndChanged,
    this.onCreateAt,
    this.colorOf,
    this.fillHeight = false,
    this.days = 7,
  });

  /// 本周周一
  final DateTime weekStart;

  final DateTime today;
  final DateTime selectedDay;

  /// 取 [from, to] 区间内的计划
  final List<PlanEntry> Function(DateTime from, DateTime to) plansBetween;

  final ValueChanged<DateTime> onSelect;
  final ValueChanged<PlanEntry> onPlanTap;

  /// 拖到某天（保留原来的时分与时长）
  final void Function(PlanEntry plan, DateTime day) onPlanDropped;

  /// 拖任务块底边改时长
  final void Function(PlanEntry plan, DateTime newEnd) onPlanEndChanged;

  /// 长按空白格新建：参数是那一格的时刻
  final ValueChanged<DateTime>? onCreateAt;

  /// 一次显示几天：7 = 一周，3 = 三天（全屏日历的「三天」视图）。
  ///
  /// 同一套时间轴，只是列数不同；三天时每列更宽，任务标题放得下。
  final int days;

  /// 撑满父级高度，时间轴覆盖 0:00–24:00（全屏日历页用）。
  ///
  /// 嵌在计划页里时只能给一个固定高度的视口：页面本身在滚，时间轴再滚就
  /// 会抢手势；全屏时反过来，页面不动、时间轴独占滚动，能把一整天看完。
  final bool fillHeight;

  /// 任务块取色：有标签用标签色，没有标签回落象限色
  final Color Function(PlanEntry plan)? colorOf;

  @override
  State<PlanWeekView> createState() => _PlanWeekViewState();
}

class _PlanWeekViewState extends State<PlanWeekView> {
  /// 15 分钟一档，太小会让手指失去控制感
  static const int _snapMinutes = 15;

  /// 正在拖底边改时长的任务（拖动中只画预览，松手才提交）
  String? _resizingId;
  DateTime? _resizeEnd;

  final ScrollController _scroll = ScrollController();
  int? _scrolledTo;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// 时间轴要覆盖的小时范围：先看这一周的计划，再留前后各一小时。
  ///
  /// 全屏时给完整 24 小时——否则默认 8:00–23:00 会让晚上 11 点后的安排
  /// 根本滚不出来。
  (int, int) _hourRange(List<PlanEntry> plans, {bool fullDay = false}) {
    if (fullDay) {
      return (0, 24);
    }
    int first = 8;
    int last = 23;
    for (final PlanEntry plan in plans) {
      if (plan.allDay) {
        continue;
      }
      if (plan.at.hour < first) {
        first = plan.at.hour;
      }
      final DateTime end = plan.hasSpan ? plan.endAt! : plan.at;
      final int endHour = end.minute > 0 ? end.hour + 1 : end.hour;
      if (endHour > last) {
        last = endHour;
      }
    }
    first = first.clamp(0, 22);
    last = last.clamp(first + 4, 24);
    return (first, last);
  }

  /// 时间轴起点变化时把滚动条拉回顶部，用户先看到最早的安排
  /// 时间轴起点变化时把滚动条放到合适位置。
  ///
  /// 全屏从 0 点画起，但没人想先看凌晨三点，所以直接落在早上七点。
  void _ensureScrolled(int firstHour, double hourHeight, bool fullDay) {
    final int key = fullDay ? -1 : firstHour;
    if (_scrolledTo == key) {
      return;
    }
    _scrolledTo = key;
    // 首帧还没布局，等一帧再滚，否则 viewport 尺寸还是 0
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) {
        return;
      }
      final double target = fullDay ? 7 * hourHeight : 0;
      _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  void _startResize(PlanEntry plan) {
    setState(() {
      _resizingId = plan.id;
      _resizeEnd = plan.hasSpan
          ? plan.endAt
          : plan.at.add(const Duration(minutes: 30));
    });
  }

  void _updateResize(double deltaMinutes) {
    final DateTime? current = _resizeEnd;
    if (current == null) {
      return;
    }
    final int next = current
        .add(Duration(minutes: deltaMinutes.round()))
        .difference(DateTime(current.year, current.month, current.day))
        .inMinutes;
    final int snapped = (next / _snapMinutes).round() * _snapMinutes;
    setState(() {
      _resizeEnd = DateTime(
        current.year,
        current.month,
        current.day,
      ).add(Duration(minutes: snapped));
    });
  }

  void _finishResize(PlanEntry plan) {
    final DateTime? end = _resizeEnd;
    setState(() {
      _resizingId = null;
      _resizeEnd = null;
    });
    if (end == null || !end.isAfter(plan.at)) {
      return;
    }
    if (plan.endAt != null && end == plan.endAt) {
      return;
    }
    widget.onPlanEndChanged(plan, end);
  }

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    final DateTime start = DateUtils.dateOnly(widget.weekStart);
    final DateTime end = start.add(Duration(days: widget.days - 1));
    final List<PlanEntry> weekPlans = widget.plansBetween(start, end);
    final (int firstHour, int lastHour) = _hourRange(
      weekPlans,
      fullDay: widget.fillHeight,
    );

    final Widget body = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double hourHeight = constraints.maxWidth >= 720 ? 52 : 46;
        _ensureScrolled(firstHour, hourHeight, widget.fillHeight);
        // 全屏时把父级给的高度全用上，内容比视口高就自己滚；
        // 嵌在页面里时只能给固定视口，否则会和页面的滚动抢手势。
        final bool canFill =
            widget.fillHeight &&
            constraints.hasBoundedHeight &&
            constraints.maxHeight.isFinite;
        final double bodyHeight = canFill
            ? constraints.maxHeight
            : ((lastHour - firstHour) * hourHeight + hourHeight * 0.5).clamp(
                240.0,
                560.0,
              );
        return SizedBox(
          height: bodyHeight,
          child: Scrollbar(
            controller: _scroll,
            child: SingleChildScrollView(
              controller: _scroll,
              child: _Timeline(
                colorOf: widget.colorOf,
                weekStart: start,
                days: widget.days,
                firstHour: firstHour,
                lastHour: lastHour,
                hourHeight: hourHeight,
                plans: weekPlans
                    .where((PlanEntry plan) => !plan.allDay)
                    .toList(),
                today: widget.today,
                selectedDay: widget.selectedDay,
                resizingId: _resizingId,
                resizeEnd: _resizeEnd,
                onSelect: widget.onSelect,
                onPlanTap: widget.onPlanTap,
                onPlanDropped: widget.onPlanDropped,
                onStartResize: _startResize,
                onUpdateResize: _updateResize,
                onFinishResize: _finishResize,
                onCreateAt: widget.onCreateAt,
              ),
            ),
          ),
        );
      },
    );

    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _DayHeader(
          weekStart: start,
          days: widget.days,
          today: widget.today,
          selectedDay: widget.selectedDay,
          onSelect: widget.onSelect,
        ),
        const SizedBox(height: 6),
        _AllDayRow(
          weekStart: start,
          days: widget.days,
          plans: weekPlans.where((PlanEntry plan) => plan.allDay).toList(),
          onPlanTap: widget.onPlanTap,
          onPlanDropped: widget.onPlanDropped,
          colorOf: widget.colorOf,
        ),
        const SizedBox(height: 6),
        Divider(height: 1, thickness: 1, color: palette.border),
        // 全屏时时间轴吃掉剩下的全部高度
        if (widget.fillHeight) Expanded(child: body) else body,
      ],
    );

    if (widget.fillHeight) {
      return content;
    }
    return AppCard(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
      showShadow: false,
      child: content,
    );
  }
}

/// 周一到周日 + 日期数字
class _DayHeader extends StatelessWidget {
  const _DayHeader({
    required this.weekStart,
    required this.today,
    required this.selectedDay,
    required this.onSelect,
    this.days = 7,
  });

  final DateTime weekStart;
  final int days;
  final DateTime today;
  final DateTime selectedDay;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Row(
      children: <Widget>[
        // 与时间轴的刻度列对齐
        const SizedBox(width: _Timeline.gutterWidth),
        for (int i = 0; i < days; i++)
          Expanded(
            child: Builder(
              builder: (BuildContext context) {
                final DateTime day = weekStart.add(Duration(days: i));
                final bool isToday = DateUtils.isSameDay(day, today);
                final bool selected = DateUtils.isSameDay(day, selectedDay);
                return InkWell(
                  onTap: () => onSelect(day),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Column(
                      children: <Widget>[
                        Text(
                          DateLabels.weekdayShort(day),
                          style: TextStyle(
                            fontSize: 10,
                            height: 1.2,
                            color: isToday
                                ? scheme.primary
                                : palette.textTertiary,
                            fontWeight: isToday
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Container(
                          width: 20,
                          height: 20,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: selected
                                ? scheme.primary
                                : Colors.transparent,
                          ),
                          child: Text(
                            '${day.day}',
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.1,
                              fontWeight: selected || isToday
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: selected
                                  ? scheme.onPrimary
                                  : (isToday
                                        ? scheme.primary
                                        : palette.textSecondary),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

/// 顶部全天区：一行七格，全天任务放这里，不占时间轴
class _AllDayRow extends StatelessWidget {
  const _AllDayRow({
    required this.weekStart,
    required this.plans,
    required this.onPlanTap,
    required this.onPlanDropped,
    this.colorOf,
    this.days = 7,
  });

  final DateTime weekStart;
  final int days;
  final List<PlanEntry> plans;
  final ValueChanged<PlanEntry> onPlanTap;
  final void Function(PlanEntry plan, DateTime day) onPlanDropped;
  final Color Function(PlanEntry plan)? colorOf;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: _Timeline.gutterWidth,
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 2, right: 4),
                child: Text(
                  copy.plansAllDayLabel,
                  style: TextStyle(
                    fontSize: 9,
                    height: 1.2,
                    color: palette.textTertiary,
                  ),
                ),
              ),
            ),
          ),
          for (int i = 0; i < days; i++)
            Expanded(
              child: Builder(
                builder: (BuildContext context) {
                  final DateTime day = weekStart.add(Duration(days: i));
                  final List<PlanEntry> dayPlans = plans
                      .where(
                        (PlanEntry plan) => DateUtils.isSameDay(plan.at, day),
                      )
                      .toList();
                  return DragTarget<PlanEntry>(
                    onWillAcceptWithDetails: (DragTargetDetails<PlanEntry> d) =>
                        !DateUtils.isSameDay(d.data.at, day) || d.data.allDay,
                    onAcceptWithDetails: (DragTargetDetails<PlanEntry> d) =>
                        onPlanDropped(d.data, day),
                    builder:
                        (
                          BuildContext context,
                          List<PlanEntry?> candidates,
                          List<dynamic> rejected,
                        ) {
                          final bool hovering = candidates.isNotEmpty;
                          return Container(
                            margin: const EdgeInsets.all(1),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 1,
                              vertical: 1,
                            ),
                            constraints: const BoxConstraints(minHeight: 22),
                            decoration: BoxDecoration(
                              color: hovering
                                  ? Theme.of(context).colorScheme.primary
                                        .withValues(alpha: 0.10)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                for (final PlanEntry plan in dayPlans.take(2))
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 2),
                                    child: _AllDayChip(
                                      plan: plan,
                                      colorOf: colorOf,
                                      onTap: () => onPlanTap(plan),
                                    ),
                                  ),
                                if (dayPlans.length > 2)
                                  Text(
                                    '+${dayPlans.length - 2}',
                                    style: TextStyle(
                                      fontSize: 8.5,
                                      color: palette.textTertiary,
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _AllDayChip extends StatelessWidget {
  const _AllDayChip({required this.plan, required this.onTap, this.colorOf});

  final PlanEntry plan;
  final VoidCallback onTap;
  final Color Function(PlanEntry plan)? colorOf;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final Color color = plan.isDone
        ? palette.textTertiary.withValues(alpha: 0.5)
        : (colorOf?.call(plan) ??
              palette.quadrantColor(plan.quadrant.paletteIndex));

    final Widget chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        plan.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 9,
          height: 1.2,
          color: palette.textPrimary,
          decoration: plan.isDone ? TextDecoration.lineThrough : null,
        ),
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

/// 时间轴本体：刻度列 + 七列小时格 + 任务块
class _Timeline extends StatelessWidget {
  const _Timeline({
    required this.weekStart,
    required this.firstHour,
    required this.lastHour,
    required this.hourHeight,
    required this.plans,
    required this.today,
    required this.selectedDay,
    required this.resizingId,
    required this.resizeEnd,
    required this.onSelect,
    required this.onPlanTap,
    required this.onPlanDropped,
    required this.onStartResize,
    required this.onUpdateResize,
    required this.onFinishResize,
    this.onCreateAt,
    this.colorOf,
    this.days = 7,
  });

  /// 列数：7 = 一周，3 = 三天
  final int days;

  /// 左侧小时刻度列宽度
  /// 左侧时间刻度的宽度。
  ///
  /// 26 装不下 `08:00`（会折成两行「08:0 / 0」），留到 34 才够一行。
  static const double gutterWidth = 34;

  final DateTime weekStart;
  final int firstHour;
  final int lastHour;
  final double hourHeight;
  final List<PlanEntry> plans;
  final DateTime today;
  final DateTime selectedDay;
  final String? resizingId;
  final DateTime? resizeEnd;
  final ValueChanged<DateTime> onSelect;
  final ValueChanged<PlanEntry> onPlanTap;
  final void Function(PlanEntry plan, DateTime day) onPlanDropped;
  final ValueChanged<PlanEntry> onStartResize;
  final ValueChanged<double> onUpdateResize;
  final ValueChanged<PlanEntry> onFinishResize;
  final ValueChanged<DateTime>? onCreateAt;
  final Color Function(PlanEntry plan)? colorOf;

  double _topOf(DateTime time) =>
      (time.hour - firstHour) * hourHeight + time.minute / 60 * hourHeight;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final int hours = lastHour - firstHour;
    final double bodyHeight = hours * hourHeight;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: gutterWidth,
          height: bodyHeight,
          child: Column(
            children: <Widget>[
              for (int h = firstHour; h < lastHour; h++)
                SizedBox(
                  height: hourHeight,
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2, right: 4),
                      child: Text(
                        '${h.toString().padLeft(2, '0')}:00',
                        maxLines: 1,
                        softWrap: false,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 9,
                          height: 1,
                          color: palette.textTertiary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        for (int i = 0; i < days; i++)
          Expanded(
            child: Builder(
              builder: (BuildContext context) {
                final DateTime day = weekStart.add(Duration(days: i));
                final List<PlanEntry> dayPlans = plans
                    .where(
                      (PlanEntry plan) => DateUtils.isSameDay(plan.at, day),
                    )
                    .toList();
                final bool isToday = DateUtils.isSameDay(day, today);
                return Container(
                  height: bodyHeight,
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: palette.border, width: 0.6),
                    ),
                  ),
                  child: Stack(
                    children: <Widget>[
                      // 小时格：既是背景网格，也是拖放目标
                      Column(
                        children: <Widget>[
                          for (int h = firstHour; h < lastHour; h++)
                            _HourCell(
                              day: day,
                              hour: h,
                              height: hourHeight,
                              highlighted: isToday,
                              onSelect: onSelect,
                              onDropped: onPlanDropped,
                              onCreateAt: onCreateAt,
                            ),
                        ],
                      ),
                      for (final PlanEntry plan in dayPlans)
                        _PositionedBlock(
                          plan: plan,
                          colorOf: colorOf,
                          top: _topOf(plan.at),
                          hourHeight: hourHeight,
                          resizing: resizingId == plan.id,
                          resizeEnd: resizingId == plan.id ? resizeEnd : null,
                          onTap: () => onPlanTap(plan),
                          onStartResize: () => onStartResize(plan),
                          onUpdateResize: onUpdateResize,
                          onFinishResize: () => onFinishResize(plan),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _HourCell extends StatelessWidget {
  const _HourCell({
    required this.day,
    required this.hour,
    required this.height,
    required this.highlighted,
    required this.onSelect,
    required this.onDropped,
    this.onCreateAt,
  });

  final DateTime day;
  final int hour;
  final double height;
  final bool highlighted;
  final ValueChanged<DateTime> onSelect;
  final void Function(PlanEntry plan, DateTime day) onDropped;
  final ValueChanged<DateTime>? onCreateAt;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return DragTarget<PlanEntry>(
      onWillAcceptWithDetails: (DragTargetDetails<PlanEntry> d) =>
          !(DateUtils.isSameDay(d.data.at, day) && d.data.at.hour == hour),
      onAcceptWithDetails: (DragTargetDetails<PlanEntry> d) =>
          onDropped(d.data, DateTime(day.year, day.month, day.day, hour)),
      builder:
          (
            BuildContext context,
            List<PlanEntry?> candidates,
            List<dynamic> rejected,
          ) {
            final bool hovering = candidates.isNotEmpty;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelect(day),
              onLongPress: onCreateAt == null
                  ? null
                  : () => onCreateAt!(
                      DateTime(day.year, day.month, day.day, hour),
                    ),
              child: Container(
                height: height,
                decoration: BoxDecoration(
                  color: hovering
                      ? Theme.of(context).colorScheme.primary
                            .withValues(alpha: 0.10)
                      : (highlighted
                            ? Theme.of(context).colorScheme.primary
                                  .withValues(alpha: 0.02)
                            : Colors.transparent),
                  border: Border(
                    top: BorderSide(
                      color: palette.border.withValues(alpha: 0.6),
                      width: 0.6,
                    ),
                  ),
                ),
              ),
            );
          },
    );
  }
}

/// 时间轴上的任务块：高度 = 时长，可拖动改时间、拖底边改时长
class _PositionedBlock extends StatelessWidget {
  const _PositionedBlock({
    required this.plan,
    required this.top,
    required this.hourHeight,
    required this.resizing,
    required this.resizeEnd,
    required this.onTap,
    required this.onStartResize,
    required this.onUpdateResize,
    required this.onFinishResize,
    this.colorOf,
  });

  final PlanEntry plan;
  final Color Function(PlanEntry plan)? colorOf;
  final double top;
  final double hourHeight;
  final bool resizing;
  final DateTime? resizeEnd;
  final VoidCallback onTap;
  final VoidCallback onStartResize;
  final ValueChanged<double> onUpdateResize;
  final VoidCallback onFinishResize;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final Color color = plan.isDone
        ? palette.textTertiary.withValues(alpha: 0.55)
        : (colorOf?.call(plan) ??
              palette.quadrantColor(plan.quadrant.paletteIndex));

    final DateTime end = resizeEnd ?? plan.endAt ?? plan.at;
    final double minutes = end.difference(plan.at).inMinutes.toDouble();
    // 单个时刻（没有结束时间）画成一个矮块，仍然能点、能拖
    final double height = minutes <= 0
        ? 20
        : (minutes / 60 * hourHeight).clamp(20.0, hourHeight * 8);

    final String timeText = minutes <= 0
        ? DateLabels.time(plan.at)
        : '${DateLabels.time(plan.at)}–${DateLabels.time(end)}';

    final Widget block = Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: plan.isDone ? 0.10 : 0.16),
        borderRadius: BorderRadius.circular(5),
        border: Border(left: BorderSide(color: color, width: 2.5)),
      ),
      padding: const EdgeInsets.fromLTRB(4, 2, 3, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            plan.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: palette.textPrimary,
              decoration: plan.isDone ? TextDecoration.lineThrough : null,
            ),
          ),
          if (height >= 32)
            Text(
              timeText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 8.5, height: 1.2, color: color),
            ),
        ],
      ),
    );

    return Positioned(
      top: top,
      left: 1,
      right: 1,
      height: height,
      child: LongPressDraggable<PlanEntry>(
        data: plan,
        feedback: Material(
          color: Colors.transparent,
          child: _DragGhost(plan: plan),
        ),
        childWhenDragging: Opacity(opacity: 0.3, child: block),
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(5),
                child: block,
              ),
            ),
            // 底边拖拽条：只在有时间段时出现，太矮的块不放（点不准）
            if (plan.hasSpan && height >= 26)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 10,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (_) => onStartResize(),
                  onVerticalDragUpdate: (DragUpdateDetails details) =>
                      onUpdateResize(details.delta.dy / hourHeight * 60),
                  onVerticalDragEnd: (_) => onFinishResize(),
                  child: Center(
                    child: Container(
                      width: 14,
                      height: 2,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: resizing ? 0.9 : 0.45),
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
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
