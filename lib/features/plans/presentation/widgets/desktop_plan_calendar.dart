import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/state/app_scope.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/theme_toggle_button.dart';
import 'desktop_calendar_agenda.dart';
import 'desktop_calendar_overview.dart';
import 'desktop_calendar_timeline.dart';
import 'plan_quick_actions.dart';

enum DesktopCalendarView {
  year('年'),
  month('月'),
  week('周'),
  twoWeeks('两周'),

  threeDays('三天'),
  agenda('日程'),
  today('今日待办');

  const DesktopCalendarView(this.label);
  final String label;

  DateTime shift(DateTime date, int direction) {
    if (this == year || this == month) {
      final targetMonth = DateTime(
        date.year + (this == year ? direction : 0),
        date.month + (this == month ? direction : 0),
      );
      final end = DateUtils.getDaysInMonth(targetMonth.year, targetMonth.month);
      return DateTime(
        targetMonth.year,
        targetMonth.month,
        date.day.clamp(1, end),
      );
    }
    final span = switch (this) {
      week => 7,
      twoWeeks => 14,
      threeDays => 3,
      agenda => 30,
      _ => 1,
    };
    return daysFrom(date, direction * span);
  }

  static DateTime daysFrom(DateTime date, int days) =>
      DateTime(date.year, date.month, date.day + days);

  ({DateTime start, DateTime end}) range(DateTime date) {
    final monday = daysFrom(date, 1 - date.weekday);
    final first = DateTime(date.year, date.month);
    final calendarStart = daysFrom(first, 1 - first.weekday);
    return switch (this) {
      year => (start: DateTime(date.year), end: DateTime(date.year + 1)),
      month => (start: calendarStart, end: daysFrom(calendarStart, 42)),
      week => (start: monday, end: daysFrom(monday, 7)),
      twoWeeks => (start: monday, end: daysFrom(monday, 14)),
      today => (start: DateUtils.dateOnly(date), end: daysFrom(date, 1)),
      threeDays => (start: DateUtils.dateOnly(date), end: daysFrom(date, 3)),
      agenda => (start: DateUtils.dateOnly(date), end: daysFrom(date, 30)),
    };
  }
}

typedef DesktopCalendarRequest = ({DesktopCalendarView view, DateTime date});

class DesktopPlanCalendar extends StatefulWidget {
  const DesktopPlanCalendar({
    super.key,
    required this.onCreate,
    required this.onSlotCreate,
    required this.onEdit,
    this.request,
    this.todayBoard,
  });
  final Widget? todayBoard;
  final ValueChanged<DateTime> onCreate;
  final ValueChanged<DateTime> onSlotCreate;
  final ValueChanged<PlanEntry> onEdit;
  final ValueListenable<DesktopCalendarRequest?>? request;

  @override
  State<DesktopPlanCalendar> createState() => _DesktopPlanCalendarState();
}

class _DesktopPlanCalendarState extends State<DesktopPlanCalendar> {
  DateTime? _date;
  DesktopCalendarView _view = DesktopCalendarView.week;

  @override
  void initState() {
    super.initState();
    widget.request?.addListener(_applyRequest);
    final request = widget.request?.value;
    if (request != null) {
      _view = request.view;
      _date = request.date;
    }
  }

  @override
  void didUpdateWidget(DesktopPlanCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.request != widget.request) {
      oldWidget.request?.removeListener(_applyRequest);
      widget.request?.addListener(_applyRequest);
      _applyRequest();
    }
  }

  @override
  void dispose() {
    widget.request?.removeListener(_applyRequest);
    super.dispose();
  }

  void _applyRequest() {
    final request = widget.request?.value;
    if (request == null) return;
    setState(() {
      _view = request.view;
      _date = DateUtils.dateOnly(request.date);
    });
  }

  void _select(DateTime date) =>
      setState(() => _date = DateUtils.dateOnly(date));

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final date = _view == DesktopCalendarView.today
        ? state.today
        : (_date ?? state.today);
    final range = _view.range(date);
    final plans = state.plansBetween(range.start, range.end);
    final scheme = Theme.of(context).colorScheme;
    final palette = AppPalette.of(context);
    String rangeTitle(DateTime from, DateTime end) {
      final last = DesktopCalendarView.daysFrom(end, -1);
      return '${from.year}年${DateLabels.monthDay(from)}–${from.year != last.year ? '${last.year}年' : ''}${DateLabels.monthDay(last)}';
    }

    final title = switch (_view) {
      DesktopCalendarView.today => '今日待办',
      DesktopCalendarView.year => '${date.year}年',
      DesktopCalendarView.month => DateLabels.monthTitle(date),

      _ => rangeTitle(range.start, range.end),
    };
    Future<void> reschedule(PlanEntry entry, DateTime at) async {
      if (entry.at.toLocal() == at) return;
      final choice = await showPlannerRescheduleChoice(
        context,
        plan: entry,
        target: at,
        conflicts: state.planRescheduleConflicts(entry.id, at),
        keepOriginalTime: false,
      );
      if (!context.mounted || choice == PlanRescheduleChoice.cancel) return;
      if (choice == PlanRescheduleChoice.skipOccurrence) {
        await skipPlannerOccurrenceWithUndo(context, state, entry.id);
        return;
      }
      await movePlannerOccurrenceWithUndo(
        context, state, plan: entry, target: at,
        allowConflict: choice == PlanRescheduleChoice.keepBoth,
        onMoved: (moved) { if (mounted) _select(moved); },
      );
    }

    Widget dateNav() => Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          height: 34,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: palette.textPrimary,
              side: BorderSide(color: palette.border),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            onPressed: () => _select(state.today),
            child: const Text('今天'),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: palette.border),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PeriodArrow(
                tooltip: '上一段',
                icon: Icons.chevron_left_rounded,
                onPressed: () => _select(_view.shift(date, -1)),
              ),
              Container(width: 1, height: 17, color: palette.border),
              _PeriodArrow(
                tooltip: '下一段',
                icon: Icons.chevron_right_rounded,
                onPressed: () => _select(_view.shift(date, 1)),
              ),
            ],
          ),
        ),
      ],
    );

    // The dates aren't navigable in Today, but the date controls keep their
    // footprint so the adjacent view shortcuts never move on selection.
    Widget fixedDateNav() => Visibility(
      visible: _view != DesktopCalendarView.today,
      maintainState: true,
      maintainAnimation: true,
      maintainSize: true,
      child: dateNav(),
    );

    Widget periodHeading() => Tooltip(
      message: title,
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w700, color: palette.textPrimary),
      ),
    );
    Widget viewSwitcher() => DecoratedBox(
      decoration: BoxDecoration(
        color: palette.cardSubtle,
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Wrap(
          spacing: 1,
          runSpacing: 1,
          children: [
            for (final view in DesktopCalendarView.values)
              ChoiceChip(
                key: ValueKey(view),
                label: Text(view.label),
                selected: view == _view,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                side: BorderSide.none,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
                backgroundColor: Colors.transparent,
                selectedColor: palette.card,
                padding: const EdgeInsets.symmetric(horizontal: 1),
                labelPadding: const EdgeInsets.symmetric(horizontal: 7),
                labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: view == _view ? scheme.primary : palette.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (selected) {
                  if (selected) setState(() => _view = view);
                },
              ),
          ],
        ),
      ),
    );

    final viewport = MediaQuery.sizeOf(context);
    final inset = viewport.width < 580 ? 10.0 : 22.0;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(inset, 12, inset, 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxHeight < 145) return const SizedBox.shrink();
            final compactHeader =
                constraints.maxWidth < 560 || constraints.maxHeight < 470;
            // Keep the controls in a compact single row at desktop widths.
            // Reserve room for scaled Chinese labels instead of squeezing them.
            final wideToolbar =
                constraints.maxWidth >=
                760 * MediaQuery.textScalerOf(context).scale(13) / 13;
            final addPlan = constraints.maxWidth >= 470
                ? SizedBox(
                    height: 34,
                    child: FilledButton.icon(
                      key: const ValueKey('desktop-calendar-add'),
                      onPressed: () => widget.onCreate(date),
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('新建计划'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  )
                : IconButton(
                    key: const ValueKey('desktop-calendar-add'),
                    tooltip: '新建计划',
                    onPressed: () => widget.onCreate(date),
                    icon: Icon(Icons.add_circle_outline, color: scheme.primary),
                  );
            final showMonthInspector =
                _view == DesktopCalendarView.month &&
                constraints.maxWidth >= 980 &&
                constraints.maxHeight >= 400;
            final board = switch (_view) {
              DesktopCalendarView.today =>
                widget.todayBoard ?? const SizedBox.shrink(),
              DesktopCalendarView.year => DesktopYearBoard(
                date: date,
                today: state.today,
                plans: plans,
                onPlan: widget.onEdit,
                onDate: (value) => setState(() {
                  _date = DateUtils.dateOnly(value);
                  _view = DesktopCalendarView.agenda;
                }),
              ),
              DesktopCalendarView.month ||
              DesktopCalendarView.twoWeeks => DesktopMonthBoard(
                date: date,
                weeks: _view == DesktopCalendarView.twoWeeks ? 2 : null,
                today: state.today,
                plans: plans,
                onDate: _select,
                onCreate: widget.onCreate,
                onOverflow: (value) {
                  if (showMonthInspector) {
                    _select(value);
                  } else {
                    setState(() {
                      _date = DateUtils.dateOnly(value);
                      _view = DesktopCalendarView.agenda;
                    });
                  }
                },
                onPlan: widget.onEdit,
                onReschedule: reschedule,
              ),
              DesktopCalendarView.week ||
              DesktopCalendarView.threeDays => DesktopHourBoard(
                date: date,
                today: state.today,
                week: _view == DesktopCalendarView.week,
                days: _view == DesktopCalendarView.threeDays ? 3 : null,
                plans: plans,
                onDate: _select,
                onPlan: widget.onEdit,
                onCreate: widget.onSlotCreate,
                onReschedule: reschedule,
              ),
              DesktopCalendarView.agenda => DesktopAgendaBoard(
                plans: plans,
                today: state.today,
                onPlan: widget.onEdit,
                onCreate: () => widget.onCreate(date),
              ),
            };
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wideToolbar)
                  Row(
                    children: [
                      fixedDateNav(),
                      const SizedBox(width: 12),
                      Expanded(child: periodHeading()),
                      const SizedBox(width: 10),
                      viewSwitcher(),
                      const SizedBox(width: 8),
                      addPlan,
                      const SizedBox(width: 4),
                      const ThemeToggleButton(),
                    ],
                  )
                else ...[
                  Row(
                    children: [
                      Expanded(child: periodHeading()),
                      const ThemeToggleButton(),
                      const SizedBox(width: 6),
                      addPlan,
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [fixedDateNav(), viewSwitcher()],
                  ),
                ],
                SizedBox(height: compactHeader ? 6 : 12),
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: palette.card,
                      border: Border.all(color: palette.border),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: showMonthInspector
                          ? Row(
                              children: [
                                Expanded(child: board),
                                VerticalDivider(
                                  width: 1,
                                  color: palette.border,
                                ),
                                SizedBox(
                                  width: (constraints.maxWidth * .22).clamp(
                                    208.0,
                                    308.0,
                                  ),
                                  child: DesktopAgendaBoard(
                                    plans: state.plansOn(date),
                                    today: state.today,
                                    onPlan: widget.onEdit,
                                    onCreate: () => widget.onCreate(date),
                                    emptyText: '这天还没有计划',
                                    selectedDay: date,
                                  ),
                                ),
                              ],
                            )
                          : board,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PeriodArrow extends StatelessWidget {
  const _PeriodArrow({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    icon: Icon(icon, size: 19),
    color: AppPalette.of(context).textPrimary,
    constraints: const BoxConstraints.tightFor(width: 33, height: 32),
    padding: EdgeInsets.zero,
    onPressed: onPressed,
  );
}
