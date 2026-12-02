import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/theme/app_palette.dart';
import '../../../shared/models/plan_entry.dart';
import '../../../shared/utils/date_labels.dart';
import '../../../shared/utils/feedback.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/progress.dart';
import '../../../shared/widgets/theme_toggle_button.dart';
import 'widgets/add_plan_card.dart';
import 'widgets/month_calendar.dart';
import 'widgets/plan_editor_sheet.dart';
import 'widgets/plan_entry_card.dart';
import 'widgets/week_date_strip.dart';

/// 计划页：月份 + 一周日期条（可展开成整月）+ 当日日程。
///
/// 计划与待办是两套数据：这里只管「哪天几点要做什么」，
/// 不显示待办，也不读写待办的计时配置。
class PlansPage extends StatefulWidget {
  const PlansPage({super.key});

  @override
  State<PlansPage> createState() => _PlansPageState();
}

class _PlansPageState extends State<PlansPage> {
  /// 当前选中的日期，为空表示「今天」
  DateTime? _selectedDay;

  /// 月历正在看的月份（为空表示跟着选中日期走）
  DateTime? _month;

  /// 周视图（默认）还是整月视图
  bool _expanded = false;

  /// 首次拿到屏幕宽度后决定默认展开与否：平板上周条只占一行，
  /// 横向空间全空着，直接给整月；手机继续保持周视图。
  bool _expandedInitialised = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_expandedInitialised) {
      return;
    }
    _expandedInitialised = true;
    // 700dp 起算平板（见表单页同样的判断），竖屏也够放下整月。
    _expanded = MediaQuery.sizeOf(context).width >= 700;
  }

  static DateTime _monthOf(DateTime day) => DateTime(day.year, day.month);

  /// 翻月：选中日期跟着进到目标月，日号超出就压到该月最后一天。
  ///
  /// 跨年不需要特殊处理——`DateTime(year, month + 1)` 会自动进位。
  void _shiftMonth(DateTime today, int delta) {
    final DateTime day = _selectedDay ?? today;
    final DateTime base = _month ?? _monthOf(day);
    final DateTime target = DateTime(base.year, base.month + delta);
    final int lastDay = DateUtils.getDaysInMonth(target.year, target.month);
    final int dayNumber = day.day.clamp(1, lastDay);
    setState(() {
      _month = target;
      _selectedDay = DateTime(target.year, target.month, dayNumber);
    });
  }

  void _goToday(DateTime today) {
    setState(() {
      _selectedDay = today;
      _month = _monthOf(today);
    });
  }

  void _selectDay(DateTime day) {
    setState(() {
      _selectedDay = day;
      _month = _monthOf(day);
    });
  }

  void _toggleCalendar(DateTime day) {
    setState(() {
      _expanded = !_expanded;
      // 收起时保持选中那天所在的月份，下次展开不会跳到别的月
      _month = _monthOf(day);
    });
  }

  Future<void> _openPlanEditor(DateTime day, {PlanEntry? plan}) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        return PlanEditorSheet(
          initialDay: day,
          initialPlan: plan,
          onSubmit: (PlanEditorResult result) {
            if (plan == null) {
              state.addPlan(
                title: result.title,
                at: result.at,
                note: result.note,
              );
              if (mounted) {
                showAppToast(context, copy.planAddedToast);
              }
              return;
            }
            state.updatePlan(
              plan.id,
              title: result.title,
              at: result.at,
              note: result.note,
            );
            if (mounted) {
              showAppToast(context, copy.planEditedToast);
            }
          },
          onDelete: plan == null ? null : () => _confirmDeletePlan(plan),
        );
      },
    );
  }

  Future<void> _confirmDeletePlan(PlanEntry plan) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(copy.planDeleteTitle),
          content: Text(copy.planDeleteMessage),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(copy.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(copy.delete),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) {
      return;
    }
    if (state.deletePlan(plan.id)) {
      showAppToast(context, copy.planDeletedToast);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final AppCopy copy = CopyScope.of(context);

    final DateTime day = _selectedDay ?? state.today;
    final DateTime shownMonth = _expanded
        ? (_month ?? _monthOf(day))
        : _monthOf(day);
    final List<PlanEntry> plans = state.plansOn(day);

    final Widget calendar = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            if (_expanded)
              IconButton(
                tooltip: copy.plansPrevMonth,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_left_rounded, size: 20),
                onPressed: () => _shiftMonth(state.today, -1),
              ),
            Text(DateLabels.monthTitle(shownMonth), style: textTheme.titleLarge),
            if (_expanded)
              IconButton(
                tooltip: copy.plansNextMonth,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_right_rounded, size: 20),
                onPressed: () => _shiftMonth(state.today, 1),
              ),
            const Spacer(),
            TextButton.icon(
              onPressed: () => _goToday(state.today),
              icon: const Icon(Icons.today_rounded, size: 15),
              label: Text(copy.plansBackToToday),
            ),
            IconButton(
              tooltip: _expanded ? copy.plansCalendarCollapse : copy.plansCalendarExpand,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                _expanded ? Icons.calendar_view_week_rounded : Icons.calendar_month_rounded,
                size: 20,
                color: palette.textSecondary,
              ),
              onPressed: () => _toggleCalendar(day),
            ),
          ],
        ),
        const SizedBox(height: 8),
        AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: _expanded
                ? MonthCalendar(
                    key: const ValueKey<String>('month-calendar'),
                    month: shownMonth,
                    selectedDay: day,
                    today: state.today,
                    hasPlans: state.hasPlansOn,
                    onSelect: _selectDay,
                    onMonthChange: (int delta) => _shiftMonth(state.today, delta),
                  )
                : WeekDateStrip(
                    key: const ValueKey<String>('week-strip'),
                    selectedDay: day,
                    today: state.today,
                    onSelect: _selectDay,
                    hasPlans: state.hasPlansOn,
                  ),
          ),
        ),
      ],
    );
    final Widget list = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(DateLabels.monthDayWithWeekday(day), style: textTheme.titleMedium),
            const Spacer(),
            TagPill(label: copy.plansCountLabel(plans.length), color: palette.textSecondary),
          ],
        ),
        const SizedBox(height: 12),
        if (plans.isEmpty)
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: EmptyState(
              icon: Icons.event_note_rounded,
              title: copy.plansEmptyTitle,
              message: copy.plansEmptyMessage,
            ),
          )
        else
          Column(
            children: <Widget>[
              for (final PlanEntry plan in plans)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: PlanEntryCard(
                    plan: plan,
                    onEdit: () => _openPlanEditor(day, plan: plan),
                    onDelete: () => _confirmDeletePlan(plan),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 8),
        AddPlanCard(onTap: () => _openPlanEditor(day)),
      ],
    );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= 900;
        return AppPage(
          children: <Widget>[
            PageHeader(
              title: copy.plansTitle,
              subtitle: copy.plansSubtitle,
              trailing: const ThemeToggleButton(),
            ),
            const SizedBox(height: 18),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(flex: 3, child: calendar),
                  const SizedBox(width: 28),
                  Expanded(flex: 2, child: list),
                ],
              )
            else ...<Widget>[
              calendar,
              const SizedBox(height: 22),
              list,
            ],
          ],
        );
      },
    );
  }
}
