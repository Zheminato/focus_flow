import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/theme/app_motion.dart';
import '../../../app/theme/app_palette.dart';
import '../../../shared/models/plan_entry.dart';
import '../../../shared/models/plan_series.dart';
import '../../../shared/models/recurrence_rule.dart';
import '../../../shared/models/tag.dart';
import '../../../shared/utils/date_labels.dart';
import '../../../shared/utils/feedback.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/header_search.dart';
import '../../../shared/widgets/list_toolbar.dart';
import '../../../shared/widgets/motion.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/progress.dart';
import '../../sync/presentation/widgets/sync_quick_button.dart';
import '../../tasks/presentation/widgets/tag_manager_sheet.dart';
import '../application/plan_query.dart';
import 'plans_calendar_page.dart';
import 'widgets/add_plan_card.dart';
import 'widgets/plan_date_section.dart';
import 'widgets/plan_editor_sheet.dart';
import 'widgets/plan_entry_card.dart';

/// 计划页：日期选择区（折叠月历 + 一周日期条）+ 未安排任务 + 当日日程。
///
/// 计划与待办是两套数据：这里只管「哪天几点要做什么」，
/// 不显示待办，也不读写待办的计时配置。
///
/// 日历（月 / 周时间轴）挪到了独立的 [PlansCalendarPage]：嵌在页面里时它
/// 自己会滚、外面还有一层页面滚动，手势互相抢，高度也只够看到半截时间轴。
/// 本页只保留「这一天有什么」与一个轻量的折叠月历——那个月历只用来快速
/// 换日期，格子里打点表示那天有计划，不画计划条也不做拖放。
/// 页头的日历按钮点开才是整屏日历。
///
/// V1.1.0 的界面规则：
/// - 在日历上移动 / 修改重复计划，必须先问「仅本次」还是「整个系列」，
///   绝不静默改掉整条系列；
/// - 右上角放同步按钮（主题切换挪进了设置页）。
class PlansPage extends StatefulWidget {
  const PlansPage({super.key});

  @override
  State<PlansPage> createState() => _PlansPageState();
}

class _PlansPageState extends State<PlansPage> {
  /// 当前选中的日期，为空表示「今天」
  DateTime? _selectedDay;

  /// 搜索栏是否已展开（默认只是标签行边上的一个小圆钮）
  bool _searching = false;

  /// 折叠月历是否摊开
  bool _calendarOpen = false;

  /// 摊开时正在浏览的月份（收起时为 null，跟着选中的日期走）
  DateTime? _calendarMonth;

  /// 搜索 / 标签筛选 / 排序 / 归档视图的当前条件
  PlanQuery _query = const PlanQuery();

  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _initialised = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) {
      return;
    }
    _initialised = true;
    // 默认只显示某一天的安排，先把选中日前后一周补上；
    // 摊开折叠月历或进入全屏日历时，再各自补齐可视月份 / 周。
    final AppState state = AppScope.of(context);
    final DateTime day = _selectedDay ?? state.today;
    state.ensurePlanInstances(
      day.subtract(const Duration(days: 7)),
      day.add(const Duration(days: 7)),
    );
  }

  /// 打开全屏日历页。
  ///
  /// 日历必须独占一屏：嵌在页面里时它自己会滚，外面还有一层页面滚动，
  /// 手势互相抢；高度也只够看到一半的时间轴。
  Future<void> _openCalendar() async {
    final AppState state = AppScope.of(context);
    // 关闭日历时把最后看的日期带回来：用户在日历里点了某天，
    // 返回后列表就该停在那天，不用再点一次。
    final DateTime? picked = await Navigator.of(context).push<DateTime>(
      MaterialPageRoute<DateTime>(
        builder: (BuildContext routeContext) => PlansCalendarPage(
          initialDay: _selectedDay ?? state.today,
          plansOnDay: (DateTime d) => _filtered(state.plansOn(d)),
          plansBetween: (DateTime from, DateTime to) =>
              _filtered(state.plansBetween(from, to)),
          unscheduled: () => _filtered(state.unscheduledPlans),
          onPlanTap: _editPlan,
          onPlanDropped: _handleDrop,
          onPlanEndChanged: _handleResize,
          colorOf: _colorOf(state),
          onCreateAt: _createPlan,
        ),
      ),
    );
    if (picked != null && mounted) {
      _selectDay(picked);
    }
  }

  /// 计划条取色：第一个标签的颜色，没有标签回落到象限色
  Color Function(PlanEntry plan) _colorOf(AppState state) {
    final AppPalette palette = AppPalette.of(context);
    return (PlanEntry plan) {
      for (final String tagId in plan.tagIds) {
        final Tag? tag = state.tagById(tagId);
        if (tag != null) {
          return tag.displayColor;
        }
      }
      return palette.planColor(plan.quadrant);
    };
  }

  /// 收起搜索栏：关键词一并清掉，否则输入框没了、列表却还在筛，
  /// 用户会以为计划丢了。
  void _closeSearch() {
    _searchController.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = false;
      _query = _query.copyWith(search: '');
    });
  }

  void _selectDay(DateTime day) {
    setState(() {
      _selectedDay = DateUtils.dateOnly(day);
      // 选完就收起：这一步只是为了换一天，换完该看见当天的安排，
      // 而不是让整月网格继续压在列表上面。
      _calendarOpen = false;
      _calendarMonth = null;
    });
  }

  /// 摊开 / 收起折叠月历
  void _toggleCalendar() {
    final AppState state = AppScope.of(context);
    final DateTime day = _selectedDay ?? state.today;
    setState(() {
      _calendarOpen = !_calendarOpen;
      _calendarMonth = _calendarOpen ? DateTime(day.year, day.month) : null;
    });
    if (_calendarOpen) {
      _ensureCalendarMonth();
    }
  }

  /// 翻月份栏：只换正在看的月份，选中日期不动
  void _shiftCalendarMonth(int delta) {
    final AppState state = AppScope.of(context);
    final DateTime day = _selectedDay ?? state.today;
    final DateTime base = _calendarMonth ?? DateTime(day.year, day.month);
    setState(() => _calendarMonth = DateTime(base.year, base.month + delta));
    _ensureCalendarMonth();
  }

  /// 补齐当前浏览月份的重复计划实例。
  ///
  /// 不补的话，翻到别的月份时重复计划还没生成，那些日子的小圆点会漏掉——
  /// 用户会以为那个月是空的。生成是幂等的，多点几次没有副作用。
  void _ensureCalendarMonth() {
    final AppState state = AppScope.of(context);
    final DateTime day = _selectedDay ?? state.today;
    final DateTime month = _calendarMonth ?? DateTime(day.year, day.month);
    state.ensurePlanInstances(
      month.subtract(const Duration(days: 7)),
      DateTime(month.year, month.month + 1, 0).add(const Duration(days: 7)),
    );
  }

  // ---------------------------------------------------------------------------
  // 新建 / 编辑
  // ---------------------------------------------------------------------------

  Future<void> _createPlan(DateTime at) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => PlanEditorSheet(
        initialDay: at,
        onSubmit: (PlanEditorResult result) {
          if (result.isRepeating) {
            state.createRecurringPlan(
              title: result.title,
              startAt: result.at,
              rule: _ruleOf(result),
              endAt: result.endAt,
              note: result.note,
              quadrant: result.quadrant,
              allDay: result.allDay,
              remindBeforeMinutes: result.remindBeforeMinutes,
              remindDue: result.remindDue,
              tagIds: result.tagIds,
            );
          } else {
            state.createPlan(
              title: result.title,
              at: result.at,
              note: result.note,
              quadrant: result.quadrant,
              endAt: result.endAt,
              allDay: result.allDay,
              remindBeforeMinutes: result.remindBeforeMinutes,
              remindDue: result.remindDue,
              tagIds: result.tagIds,
            );
          }
          if (mounted) {
            _selectDay(result.at);
            showAppToast(context, copy.planAddedToast);
          }
        },
      ),
    );
  }

  /// 把编辑器里的重复选项翻成规则：星期取所选日期的星期，每月取日号
  static RecurrenceRule _ruleOf(PlanEditorResult result) {
    final RecurrenceFreq freq = result.repeatFreq ?? RecurrenceFreq.daily;
    return RecurrenceRule(
      freq: freq,
      step: result.repeatStep < 1 ? 1 : result.repeatStep,
      weekdays: freq == RecurrenceFreq.weekly
          ? <int>{result.at.weekday}
          : const <int>{},
      monthDay: freq == RecurrenceFreq.monthly ? result.at.day : null,
      until: result.repeatUntil,
    );
  }

  /// 编辑一条计划。重复计划先问「仅本次 / 整个系列」，问清之前不动数据。
  Future<void> _editPlan(PlanEntry plan) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);

    bool seriesScope = false;
    if (plan.isRecurring) {
      final bool? scope = await _askScope();
      if (scope == null || !mounted) {
        return;
      }
      seriesScope = scope;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => PlanEditorSheet(
        initialDay: plan.at,
        initialPlan: plan,
        // 重复规则在日历上以「系列」为单位修改，弹窗里不再提供第二处入口
        allowRepeat: false,
        onSubmit: (PlanEditorResult result) {
          if (seriesScope) {
            _applyToSeries(state, plan, result);
            if (mounted) {
              showAppToast(context, copy.planEditedToast);
            }
            return;
          }
          state.updatePlan(
            plan.id,
            title: result.title,
            at: result.at,
            note: result.note,
            // 显式传象限：`null` 就是「移出四象限」，不是「不改」
            quadrant: result.quadrant,
            allDay: result.allDay,
            endAt: result.endAt,
            clearEndAt: result.endAt == null,
            remindBeforeMinutes: result.remindBeforeMinutes,
            remindDue: result.remindDue,
            tagIds: result.tagIds,
          );
          state.touchPlan(plan.id);
          if (mounted) {
            showAppToast(context, copy.planEditedToast);
          }
        },
        onDelete: () => _confirmDeletePlan(plan),
      ),
    );
  }

  /// 把弹窗里的内容推广到整条系列
  void _applyToSeries(AppState state, PlanEntry plan, PlanEditorResult result) {
    final PlanSeries? series = state.seriesById(plan.seriesId ?? '');
    if (series == null) {
      return;
    }
    final DateTime anchor = DateUtils.dateOnly(series.startAt);
    final DateTime startAt = result.allDay
        ? anchor
        : DateTime(
            anchor.year,
            anchor.month,
            anchor.day,
            result.at.hour,
            result.at.minute,
          );
    final Duration? span = result.endAt?.difference(result.at);
    final DateTime? endAt =
        result.allDay || span == null || span <= Duration.zero
        ? null
        : startAt.add(span);
    state.updateRecurringSeries(
      series.copyWith(
        title: result.title,
        note: result.note,
        quadrant: result.quadrant,
        allDay: result.allDay,
        remindBeforeMinutes: result.remindBeforeMinutes,
        remindDue: result.remindDue,
        startAt: startAt,
        endAt: endAt,
        tagIds: result.tagIds,
      ),
    );
  }

  /// 「仅本次」/「整个系列」确认框。true = 整个系列，false = 仅本次，null = 取消。
  Future<bool?> _askScope() async {
    final AppCopy copy = CopyScope.of(context);
    return showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(copy.recurringScopeTitle),
        content: Text(copy.recurringScopeMessage),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(copy.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(copy.recurringScopeSingle),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(copy.recurringScopeSeries),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDeletePlan(PlanEntry plan) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);

    if (plan.isRecurring) {
      // 删一期和删整条系列是两种完全不同的后果，必须分开问
      final int? choice = await showDialog<int>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text(copy.planDeleteTitle),
          content: Text(copy.recurringScopeMessage),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(copy.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(0),
              child: Text(copy.recurringScopeSingle),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(1),
              child: Text(copy.recurringScopeSeries),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) {
        return;
      }
      final bool ok = choice == 0
          ? state.deletePlan(plan.id)
          : state.deleteSeries(plan.seriesId ?? '');
      if (ok && mounted) {
        showAppToast(context, copy.planDeletedToast);
      }
      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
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
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    if (state.deletePlan(plan.id)) {
      showAppToast(context, copy.planDeletedToast);
    }
  }

  // ---------------------------------------------------------------------------
  // 拖动：改日期 / 改时间 / 改时长
  // ---------------------------------------------------------------------------

  /// 任务被拖到某个位置。
  ///
  /// [target] 只有日期时（月视图）保留原来的时分；带时刻时（周视图）连
  /// 时间一起改。未安排的草稿被拖进日历就是「安排」，不需要二次确认。
  Future<void> _handleDrop(PlanEntry plan, DateTime target) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);

    final bool dateOnly = target.hour == 0 && target.minute == 0;
    if (!plan.scheduled) {
      final DateTime at = plan.allDay || dateOnly
          ? DateUtils.dateOnly(target)
          : DateTime(
              target.year,
              target.month,
              target.day,
              plan.at.hour,
              plan.at.minute,
            );
      final Duration? span = plan.endAt?.difference(plan.at);
      state.schedulePlan(
        plan.id,
        at,
        endAt: span == null ? null : at.add(span),
        allDay: plan.allDay,
      );
      _selectDay(target);
      if (mounted) {
        showAppToast(context, copy.plansScheduledToast);
      }
      return;
    }

    final DateTime newStart = plan.allDay || dateOnly
        ? DateTime(
            target.year,
            target.month,
            target.day,
            plan.at.hour,
            plan.at.minute,
          )
        : DateTime(
            target.year,
            target.month,
            target.day,
            target.hour,
            target.minute,
          );
    if (newStart == plan.at) {
      return;
    }

    bool seriesScope = false;
    if (plan.isRecurring) {
      final bool? scope = await _askScope();
      if (scope == null || !mounted) {
        return;
      }
      seriesScope = scope;
    }

    if (seriesScope) {
      state.shiftSeriesFromOccurrence(plan, newStart);
    } else {
      final Duration? span = plan.hasSpan
          ? plan.endAt!.difference(plan.at)
          : null;
      state.updatePlan(
        plan.id,
        at: newStart,
        endAt: span == null ? null : newStart.add(span),
        clearEndAt: span == null,
      );
    }
    _selectDay(target);
    if (mounted) {
      showAppToast(
        context,
        copy.plansMovedToast(DateLabels.monthDay(newStart)),
      );
    }
  }

  /// 周视图拖底边改时长
  Future<void> _handleResize(PlanEntry plan, DateTime newEnd) async {
    final AppState state = AppScope.of(context);
    bool seriesScope = false;
    if (plan.isRecurring) {
      final bool? scope = await _askScope();
      if (scope == null || !mounted) {
        return;
      }
      seriesScope = scope;
    }
    if (seriesScope) {
      state.shiftSeriesFromOccurrence(plan, plan.at, newEnd: newEnd);
      return;
    }
    state.updatePlan(plan.id, endAt: newEnd);
  }

  Future<void> _toggleArchive(PlanEntry plan) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    // 归档重复计划同样要问范围：归档整个系列才会停止生成未来周期
    bool wholeSeries = false;
    if (plan.isRecurring) {
      final bool? scope = await _askScope();
      if (scope == null || !mounted) {
        return;
      }
      wholeSeries = scope;
    }
    state.setPlanArchived(plan.id, !plan.archived, wholeSeries: wholeSeries);
    if (mounted) {
      showAppToast(
        context,
        plan.archived ? copy.plansRestoredToast : copy.plansArchivedToast,
      );
    }
  }

  /// 当前筛条件（标签 / 未打标签）是否命中某条计划。
  ///
  /// 搜索不参与这里：搜索是「找一条具体的」，会单独出结果列表，
  /// 不应该把日历也一起过滤掉——那样用户会以为别的计划消失了。
  bool _matchesTags(PlanEntry plan) {
    if (_query.untaggedOnly) {
      return plan.tagIds.isEmpty;
    }
    if (_query.tagIds.isNotEmpty) {
      return _query.tagIds.every(plan.tagIds.contains);
    }
    return true;
  }

  List<PlanEntry> _filtered(List<PlanEntry> source) =>
      source.where(_matchesTags).toList(growable: false);

  // ---------------------------------------------------------------------------
  // 界面
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final AppCopy copy = CopyScope.of(context);

    final DateTime day = _selectedDay ?? state.today;
    // 标签筛选对日期条与列表同时生效；搜索只影响结果列表
    final List<PlanEntry> plans = _filtered(state.plansOn(day));
    final List<PlanEntry> unscheduled = _filtered(state.unscheduledPlans);
    final List<Tag> tags = state.planTags;
    final int archivedCount = state.archivedPlans.length;
    final List<PlanEntry> archivedList = state.queryPlans(_query);
    final List<PlanEntry> searchHits = _query.search.trim().isEmpty
        ? const <PlanEntry>[]
        : state.queryPlans(_query.copyWith(archived: false));

    final Widget daySection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                DateLabels.monthDayWithWeekday(day),
                style: textTheme.titleMedium,
              ),
            ),
            TagPill(
              label: copy.plansCountLabel(plans.length),
              color: palette.textSecondary,
            ),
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
              for (int i = 0; i < plans.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: MotionListItem(
                    index: i,
                    child: PlanEntryCard(
                      plan: plans[i],
                      onEdit: () => _editPlan(plans[i]),
                      onDelete: () => _confirmDeletePlan(plans[i]),
                      onArchive: () => _toggleArchive(plans[i]),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );

    final Widget unscheduledSection = unscheduled.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: _UnscheduledSection(plans: unscheduled, onTap: _editPlan),
          );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= 1120;
        final List<Widget> pageChildren = <Widget>[
          PageHeader(
            title: copy.plansTitle,
            subtitle: copy.plansSubtitle,
            // 日历入口：点开是全屏的月 / 周视图。
            // 日历不再嵌在本页，本页只负责「这一天有什么」。
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  tooltip: copy.plansOpenCalendar,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.calendar_month_rounded,
                    size: 20,
                    color: palette.textSecondary,
                  ),
                  onPressed: _openCalendar,
                ),
                const PageActions(children: <Widget>[]),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ListToolbar(
            tags: tags,
            selectedTagIds: _query.tagIds,
            untaggedOnly: _query.untaggedOnly,
            archivedView: _query.archived,
            archivedCount: archivedCount,
            ascending: _query.ascending,
            sortOptions: <String>[
              copy.tasksSortCreated,
              copy.tasksSortName,
              copy.tasksSortLastUsed,
            ],
            selectedSort: _query.sort.index,
            onSearchTap: () => setState(() => _searching = true),
            onToggleTag: (String id) {
              final Set<String> next = <String>{..._query.tagIds};
              if (!next.remove(id)) {
                next.add(id);
              }
              setState(
                () =>
                    _query = _query.copyWith(tagIds: next, untaggedOnly: false),
              );
            },
            onUntagged: () => setState(
              () => _query = _query.copyWith(
                untaggedOnly: !_query.untaggedOnly,
                tagIds: const <String>{},
              ),
            ),
            onClearTags: () => setState(
              () => _query = _query.copyWith(
                tagIds: const <String>{},
                untaggedOnly: false,
              ),
            ),
            onAscending: () => setState(
              () => _query = _query.copyWith(ascending: !_query.ascending),
            ),
            onSort: (int index) => setState(
              () => _query = _query.copyWith(sort: PlanSortField.values[index]),
            ),
            onArchived: () => setState(
              () => _query = _query.copyWith(archived: !_query.archived),
            ),
            onManageTags: () => showTagManagerSheet(context),
            archivedTooltip: copy.plansArchivedTitle,
          ),
          AnimatedSize(
            duration: AppMotion.of(context, AppMotion.base),
            curve: AppMotion.standard,
            alignment: Alignment.topCenter,
            child: _searching
                ? Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: HeaderSearchField(
                      controller: _searchController,
                      hint: copy.plansSearchHint,
                      onChanged: (String value) => setState(
                        () => _query = _query.copyWith(search: value),
                      ),
                      onClose: _closeSearch,
                    ),
                  )
                : const SizedBox(width: double.infinity, height: 0),
          ),
          const SizedBox(height: 16),
          PlanDateSection(
            month: _calendarOpen
                ? (_calendarMonth ?? DateTime(day.year, day.month))
                : DateTime(day.year, day.month),
            selectedDay: day,
            today: state.today,
            expanded: _calendarOpen,
            hasPlans: state.hasPlansOn,
            onSelect: _selectDay,
            onToggle: _toggleCalendar,
            onMonthChange: _shiftCalendarMonth,
          ),
          const SizedBox(height: 18),
          if (searchHits.isNotEmpty) ...<Widget>[
            _ResultSection(
              title: copy.plansSearchResultTitle(searchHits.length),
              subtitle: null,
              plans: searchHits,
              onEdit: _editPlan,
              onDelete: _confirmDeletePlan,
              onArchive: _toggleArchive,
            ),
            const SizedBox(height: 18),
          ],
          if (_query.archived) ...<Widget>[
            _ResultSection(
              title: copy.plansArchivedTitle,
              subtitle: copy.plansArchiveHint,
              plans: archivedList,
              emptyMessage: copy.tasksArchivedEmpty,
              onEdit: _editPlan,
              onDelete: _confirmDeletePlan,
              onArchive: _toggleArchive,
            ),
            const SizedBox(height: 18),
          ],
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(flex: 3, child: daySection),
                const SizedBox(width: 28),
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      unscheduledSection,
                      AddPlanCard(
                        onTap: () => _createPlan(
                          DateTime(day.year, day.month, day.day, 9),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )
          else ...<Widget>[
            unscheduledSection,
            daySection,
            const SizedBox(height: 8),
            AddPlanCard(
              onTap: () =>
                  _createPlan(DateTime(day.year, day.month, day.day, 9)),
            ),
          ],
        ];

        // 中等宽度（平板竖屏 / 小横屏）不再硬挤两列：内容收窄并居中，
        // 避免左边空状态被撑得过宽、右边添加按钮孤零零一条，下面全是空白。
        // 只有真正宽裕的屏幕才启用双列。
        if (!wide && constraints.maxWidth > 760) {
          return AppPage(
            children: <Widget>[
              Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: pageChildren,
                  ),
                ),
              ),
            ],
          );
        }
        return AppPage(children: pageChildren);
      },
    );
  }
}

/// 搜索结果 / 归档列表共用的一段：标题 +（可选）说明 + 计划卡片
class _ResultSection extends StatelessWidget {
  const _ResultSection({
    required this.title,
    required this.plans,
    required this.onEdit,
    required this.onDelete,
    required this.onArchive,
    this.subtitle,
    this.emptyMessage,
  });

  final String title;
  final String? subtitle;
  final List<PlanEntry> plans;
  final String? emptyMessage;
  final ValueChanged<PlanEntry> onEdit;
  final ValueChanged<PlanEntry> onDelete;
  final ValueChanged<PlanEntry> onArchive;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: Text(title, style: textTheme.titleSmall)),
            TagPill(label: '${plans.length}', color: palette.textSecondary),
          ],
        ),
        if (subtitle != null) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            subtitle!,
            style: TextStyle(fontSize: 11.5, color: palette.textTertiary),
          ),
        ],
        const SizedBox(height: 10),
        if (plans.isEmpty)
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: EmptyState(
              icon: Icons.inventory_2_outlined,
              title: emptyMessage ?? '这里还是空的',
              message: '',
            ),
          )
        else
          for (final PlanEntry plan in plans)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: PlanEntryCard(
                plan: plan,
                onEdit: () => onEdit(plan),
                onDelete: () => onDelete(plan),
                onArchive: () => onArchive(plan),
              ),
            ),
      ],
    );
  }
}

/// 日历收起时的顶栏：这一个月 + 回到今天 + 展开
///
/// 只有一行，下面紧跟一周日期条，把屏幕高度留给当天的日程。
class _UnscheduledSection extends StatelessWidget {
  const _UnscheduledSection({required this.plans, required this.onTap});

  final List<PlanEntry> plans;
  final ValueChanged<PlanEntry> onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);

    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      showShadow: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.inbox_rounded, size: 14, color: palette.textSecondary),
              const SizedBox(width: 6),
              Text(
                copy.plansUnscheduledTitle,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(width: 6),
              TagPill(label: '${plans.length}', color: palette.textTertiary),
              const Spacer(),
              Text(
                copy.plansUnscheduledHint,
                style: TextStyle(fontSize: 10.5, color: palette.textTertiary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final PlanEntry plan in plans)
                _UnscheduledChip(plan: plan, onTap: () => onTap(plan)),
            ],
          ),
        ],
      ),
    );
  }
}

class _UnscheduledChip extends StatelessWidget {
  const _UnscheduledChip({required this.plan, required this.onTap});

  final PlanEntry plan;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final Color accent = palette.planColor(plan.quadrant);

    final Widget chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.drag_indicator_rounded, size: 12, color: accent),
          const SizedBox(width: 3),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Text(
              plan.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.2,
                color: palette.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );

    return LongPressDraggable<PlanEntry>(
      data: plan,
      feedback: Material(
        color: accent,
        borderRadius: BorderRadius.circular(8),
        elevation: 6,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(
            plan.title,
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: chip),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: chip,
      ),
    );
  }
}
