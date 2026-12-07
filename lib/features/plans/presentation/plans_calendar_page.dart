import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/theme/app_motion.dart';
import '../../../app/theme/app_palette.dart';
import '../../../shared/models/plan_entry.dart';
import '../../../shared/utils/date_labels.dart';
import '../../../shared/widgets/motion.dart';
import 'widgets/plan_month_view.dart';
import 'widgets/plan_week_view.dart';

/// 日历的三种视图：整月 / 一周 / 连续三天
enum PlanCalendarMode { month, week, threeDay }

/// 全屏日历页：月 / 周视图，铺满整屏。
///
/// 为什么从计划页里拆出来：
/// - 日历嵌在页面里时，它自己是可滚动的（周视图的时间轴），外面还套着一层
///   页面滚动，两个滚动会抢手势，滑屏经常像被卡住；
/// - 一屏里同时放日历和当天列表，两边都被压扁：时间轴只够看到 22:00，
///   列表也剩不下几行。
///
/// 拆成独立页面后，网格拿到整屏高度，滚动只发生在时间轴自己身上。
/// 顶栏做成一条紧凑的实体栏（返回 + 标题 + 今天 + 新建，下一行翻页与
/// 月 / 周切换）：悬浮按钮虽然好看，但压在网格上会挡住第一行日期，
/// 反而要额外留白，不如直接占一条栏位来得实在。
class PlansCalendarPage extends StatefulWidget {
  const PlansCalendarPage({
    super.key,
    required this.initialDay,
    required this.plansOnDay,
    required this.plansBetween,
    required this.unscheduled,
    required this.onPlanTap,
    required this.onPlanDropped,
    required this.onPlanEndChanged,
    required this.colorOf,
    this.onCreateAt,
  });

  /// 打开时落焦的日期
  final DateTime initialDay;

  /// 取某一天的计划（调用方已按标签筛好）
  final List<PlanEntry> Function(DateTime day) plansOnDay;

  /// 取区间内的计划（周视图用）
  final List<PlanEntry> Function(DateTime from, DateTime to) plansBetween;

  /// 还没安排时间的计划：底部一条托盘，长按拖进日历就完成安排。
  ///
  /// 用函数而不是列表：用户可能正开着日历就新建了一条未安排任务，
  /// 传快照的话托盘要等重开页面才更新。
  final List<PlanEntry> Function() unscheduled;

  final ValueChanged<PlanEntry> onPlanTap;
  final void Function(PlanEntry plan, DateTime day) onPlanDropped;
  final void Function(PlanEntry plan, DateTime endAt) onPlanEndChanged;

  /// 计划条取色（第一个标签的颜色 / 象限色）
  final Color Function(PlanEntry plan) colorOf;

  /// 长按空白处新建
  final ValueChanged<DateTime>? onCreateAt;

  @override
  State<PlansCalendarPage> createState() => _PlansCalendarPageState();
}

class _PlansCalendarPageState extends State<PlansCalendarPage> {
  late DateTime _day = DateUtils.dateOnly(widget.initialDay);
  late DateTime _month = DateTime(
    widget.initialDay.year,
    widget.initialDay.month,
  );
  late DateTime _weekStart = DateLabels.weekStart(widget.initialDay);

  /// 三天视图的起始日（含当天）
  late DateTime _threeStart = DateUtils.dateOnly(widget.initialDay);

  PlanCalendarMode _mode = PlanCalendarMode.month;

  bool _initialised = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) {
      return;
    }
    _initialised = true;
    _ensureInstances();
  }

  /// 把可视范围内的重复计划补齐（生成是幂等的，多调几次无副作用）
  void _ensureInstances() {
    final AppState state = AppScope.of(context);
    final (DateTime from, DateTime to) = switch (_mode) {
      PlanCalendarMode.month => (
        _month.subtract(const Duration(days: 7)),
        DateTime(_month.year, _month.month + 1, 0).add(const Duration(days: 7)),
      ),
      PlanCalendarMode.week => (
        _weekStart.subtract(const Duration(days: 7)),
        _weekStart.add(const Duration(days: 7)),
      ),
      PlanCalendarMode.threeDay => (
        _threeStart.subtract(const Duration(days: 7)),
        _threeStart.add(const Duration(days: 10)),
      ),
    };
    state.ensurePlanInstances(from, to);
  }

  /// 翻页：月视图翻月，周视图翻周，三天视图翻三天；选中日跟着走
  void _shift(int delta) {
    switch (_mode) {
      case PlanCalendarMode.month:
        final DateTime target = DateTime(_month.year, _month.month + delta);
        final int lastDay = DateUtils.getDaysInMonth(target.year, target.month);
        setState(() {
          _month = target;
          _day = DateTime(
            target.year,
            target.month,
            _day.day.clamp(1, lastDay),
          );
        });
      case PlanCalendarMode.week:
        final DateTime target = _weekStart.add(Duration(days: 7 * delta));
        setState(() {
          _weekStart = target;
          _month = DateTime(target.year, target.month);
          _day = _day.add(Duration(days: 7 * delta));
        });
      case PlanCalendarMode.threeDay:
        final DateTime target = _threeStart.add(Duration(days: 3 * delta));
        setState(() {
          _threeStart = target;
          _month = DateTime(target.year, target.month);
          _day = _day.add(Duration(days: 3 * delta));
        });
    }
    _ensureInstances();
  }

  void _selectDay(DateTime day) {
    final DateTime date = DateUtils.dateOnly(day);
    setState(() {
      _day = date;
      _month = DateTime(date.year, date.month);
      _weekStart = DateLabels.weekStart(date);
      // 点到了三天窗口之外，就把窗口挪过去，别让用户点了没反应
      final DateTime windowEnd = _threeStart.add(const Duration(days: 3));
      if (date.isBefore(_threeStart) || !date.isBefore(windowEnd)) {
        _threeStart = date;
      }
    });
  }

  void _goToday() {
    final DateTime today = AppScope.of(context).today;
    setState(() {
      _day = today;
      _month = DateTime(today.year, today.month);
      _weekStart = DateLabels.weekStart(today);
      _threeStart = DateUtils.dateOnly(today);
    });
    _ensureInstances();
  }

  void _setMode(PlanCalendarMode mode) {
    if (mode == _mode) {
      return;
    }
    setState(() => _mode = mode);
    _ensureInstances();
  }

  /// 区间标题：周视图 7 天，三天视图 3 天
  static String _rangeTitle(AppCopy copy, DateTime start, int days) {
    final DateTime from = DateUtils.dateOnly(start);
    return copy.plansWeekRange(
      DateLabels.monthDay(from),
      DateLabels.monthDay(from.add(Duration(days: days - 1))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);

    final PlanCalendarMode mode = _mode;
    final String title = switch (mode) {
      PlanCalendarMode.month => DateLabels.monthTitle(_month),
      PlanCalendarMode.week => _rangeTitle(copy, _weekStart, 7),
      PlanCalendarMode.threeDay => _rangeTitle(copy, _threeStart, 3),
    };

    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
          child: Column(
            children: <Widget>[
              _CalendarTopBar(
                title: title,
                mode: _mode,
                onMode: _setMode,
                onPrev: () => _shift(-1),
                onNext: () => _shift(1),
                onToday: _goToday,
                onBack: () => Navigator.of(context).pop(_day),
                onCreate: () => widget.onCreateAt?.call(
                  DateTime(_day.year, _day.month, _day.day, 9),
                ),
              ),
              const SizedBox(height: 2),
              Expanded(
                child: mode == PlanCalendarMode.month
                    // 换月时整块淡入一次：翻页的方向由标题里的月份说明，
                    // 网格只需要说明「内容换了」。key 按年月变化才会重播，
                    // 选中某一天（同一个月内）不重播。
                    ? MotionEnter(
                        key: ValueKey<String>(
                          'calendar-month-${_month.year}-${_month.month}',
                        ),
                        duration: AppMotion.quick,
                        lift: 4,
                        child: PlanMonthView(
                          key: const ValueKey<String>('calendar-month'),
                          month: _month,
                          selectedDay: _day,
                          today: state.today,
                          plansOnDay: widget.plansOnDay,
                          onSelect: _selectDay,
                          onPlanTap: widget.onPlanTap,
                          onPlanDropped: widget.onPlanDropped,
                          onMonthChange: _shift,
                          colorOf: widget.colorOf,
                          onCreateAt: widget.onCreateAt,
                          fillHeight: true,
                          showTitles: true,
                        ),
                      )
                    : PlanWeekView(
                        key: ValueKey<String>('calendar-${mode.name}'),
                        weekStart: mode == PlanCalendarMode.week
                            ? _weekStart
                            : _threeStart,
                        days: mode == PlanCalendarMode.week ? 7 : 3,
                        today: state.today,
                        selectedDay: _day,
                        plansBetween: widget.plansBetween,
                        onSelect: _selectDay,
                        onPlanTap: widget.onPlanTap,
                        onPlanDropped: widget.onPlanDropped,
                        onPlanEndChanged: widget.onPlanEndChanged,
                        colorOf: widget.colorOf,
                        onCreateAt: widget.onCreateAt,
                        fillHeight: true,
                      ),
              ),
              if (widget.unscheduled().isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                _UnscheduledTray(
                  plans: widget.unscheduled(),
                  onTap: widget.onPlanTap,
                  colorOf: widget.colorOf,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 顶栏：返回 + 标题 + 今天 + 新建；下一行是翻页与月 / 周切换。
class _CalendarTopBar extends StatelessWidget {
  const _CalendarTopBar({
    required this.title,
    required this.mode,
    required this.onMode,
    required this.onPrev,
    required this.onNext,
    required this.onToday,
    required this.onBack,
    required this.onCreate,
  });

  final String title;
  final PlanCalendarMode mode;
  final ValueChanged<PlanCalendarMode> onMode;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onToday;
  final VoidCallback onBack;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);

    final String prevTip = switch (mode) {
      PlanCalendarMode.month => copy.plansPrevMonth,
      PlanCalendarMode.week => copy.plansPrevWeek,
      PlanCalendarMode.threeDay => copy.plansPrevThreeDay,
    };
    final String nextTip = switch (mode) {
      PlanCalendarMode.month => copy.plansNextMonth,
      PlanCalendarMode.week => copy.plansNextWeek,
      PlanCalendarMode.threeDay => copy.plansNextThreeDay,
    };

    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            _CircleIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onTap: onBack,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Center(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            TextButton(
              onPressed: onToday,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(
                copy.plansCalendarToday,
                style: const TextStyle(fontSize: 12),
              ),
            ),
            IconButton(
              tooltip: copy.plansAddEntry,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.add_rounded,
                size: 20,
                color: palette.textSecondary,
              ),
              onPressed: onCreate,
            ),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            IconButton(
              tooltip: prevTip,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.chevron_left_rounded, size: 20),
              onPressed: onPrev,
            ),
            const SizedBox(width: 4),
            _ModeSwitch(mode: mode, onMode: onMode),
            const SizedBox(width: 4),
            IconButton(
              tooltip: nextTip,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.chevron_right_rounded, size: 20),
              onPressed: onNext,
            ),
          ],
        ),
      ],
    );
  }
}

/// 月 / 周切换：两格分段控件
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.mode, required this.onMode});

  final PlanCalendarMode mode;
  final ValueChanged<PlanCalendarMode> onMode;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);

    Widget cell(String label, PlanCalendarMode value) {
      final bool active = mode == value;
      return InkWell(
        onTap: () => onMode(value),
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: AppMotion.of(context, AppMotion.quick),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            color: active
                ? Theme.of(context).colorScheme.primary
                : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.2,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active
                  ? Theme.of(context).colorScheme.onPrimary
                  : palette.textSecondary,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: palette.cardSubtle,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          cell(copy.plansViewMonth, PlanCalendarMode.month),
          cell(copy.plansViewWeek, PlanCalendarMode.week),
          cell(copy.plansViewThreeDay, PlanCalendarMode.threeDay),
        ],
      ),
    );
  }
}

/// 圆形返回钮：带一层浅底，浮在页面背景上但占实位，不压内容
class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({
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
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: palette.cardSubtle,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 19, color: palette.textSecondary),
        ),
      ),
    );
  }
}

/// 底部「未安排」托盘：一条横向滚动的胶囊，长按拖到日历上就完成安排。
///
/// 日历拆成全屏页之后，未安排区不能留在计划页——跨页面没法拖放。
/// 这里只占一条窄条：有未安排任务时才出现，没有就完全不占地方。
class _UnscheduledTray extends StatelessWidget {
  const _UnscheduledTray({
    required this.plans,
    required this.onTap,
    required this.colorOf,
  });

  final List<PlanEntry> plans;
  final ValueChanged<PlanEntry> onTap;
  final Color Function(PlanEntry plan) colorOf;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.inbox_rounded, size: 13, color: palette.textTertiary),
            const SizedBox(width: 4),
            Text(
              copy.plansUnscheduledTitle,
              style: TextStyle(
                fontSize: 11,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              '${plans.length}',
              style: TextStyle(
                fontSize: 11,
                height: 1.2,
                color: palette.textTertiary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                copy.plansUnscheduledHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 10,
                  height: 1.2,
                  color: palette.textTertiary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 30,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: plans.length,
            separatorBuilder: (BuildContext context, int index) =>
                const SizedBox(width: 6),
            itemBuilder: (BuildContext context, int index) {
              final PlanEntry plan = plans[index];
              final Color color = colorOf(plan);
              final Widget chip = Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: palette.cardSubtle,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      plan.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.2,
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              );
              return LongPressDraggable<PlanEntry>(
                data: plan,
                feedback: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      plan.title,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    ),
                  ),
                ),
                childWhenDragging: Opacity(opacity: 0.35, child: chip),
                child: InkWell(
                  onTap: () => onTap(plan),
                  borderRadius: BorderRadius.circular(999),
                  child: chip,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
