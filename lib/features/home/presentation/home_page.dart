import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/navigation/app_destination.dart';
import '../../../app/navigation/main_shell.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../shared/models/plan_entry.dart';
import '../../../shared/utils/date_labels.dart';
import '../../../shared/utils/feedback.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/progress.dart';
import '../../plans/presentation/widgets/plan_editor_sheet.dart';
import '../../plans/presentation/widgets/planner_interactions.dart';
import '../../plans/r2/intake/commit_plan_draft.dart';
import '../../plans/r2/intake/plan_intake_panel.dart';
import '../../plans/r2/intake/natural_plan_parser.dart';
import 'widgets/desktop_today_summary.dart';
import 'widgets/greeting_header.dart';
import 'widgets/older_plan_batch_button.dart';
import 'widgets/today_completion_card.dart';
import 'widgets/today_overview_card.dart';
import 'widgets/today_plan_list.dart';

/// 首页：问候 + 今日概览 + 今日计划 + 完成情况。
///
/// 这里只放「计划」与统计概览，计时器不在首页：
/// 计时入口与运行条都在「计时」页，点底部的迷你条进入全屏专注。
class HomePage extends StatelessWidget {
  const HomePage({super.key, this.now});

  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final List<PlanEntry> plans = state.todayPlans;
    if (defaultTargetPlatform == TargetPlatform.windows) {
      return _WindowsHome(
        state: state,
        plans: plans,
        clock: now ?? DateTime.now,
      );
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= 900;
        final Widget overview = TodayOverviewCard(state: state);
        // 今日计划：标题 + 列表，宽屏下这一列只放它。
        final Widget planList = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SectionHeader(
              title: copy.homeTaskSectionTitle,
              badge: TagPill(
                label: '${state.doneTodayPlanCount}/${plans.length}',
              ),
              trailingText: copy.homeViewAll,
              onTrailingTap: () =>
                  MainShellScope.goTo(context, AppDestination.plans),
            ),
            const SizedBox(height: 8),
            TodayPlanList(
              plans: plans,
              today: state.today,
              actions: PlannerInteractions(context),
              minHeight: wide ? 280 : null,
            ),
          ],
        );
        final Widget completion = TodayCompletionCard(state: state);
        return AppPage(
          children: <Widget>[
            GreetingHeader(compact: wide),
            SizedBox(height: wide ? 18 : 22),
            if (wide)
              // 宽屏两列：左边都是「今天怎么样」的量化信息，
              // 右边是「今天要做什么」。原来左列只有一张概览卡，
              // 右列两张，两边高低差一截，下半屏整片空着。
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    flex: 5,
                    child: Column(
                      children: <Widget>[
                        overview,
                        const SizedBox(height: 22),
                        completion,
                      ],
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(flex: 6, child: planList),
                ],
              )
            else ...<Widget>[
              overview,
              const SizedBox(height: 26),
              planList,
              const SizedBox(height: 22),
              completion,
            ],
          ],
        );
      },
    );
  }
}

class _WindowsHome extends StatefulWidget {
  const _WindowsHome({
    required this.state,
    required this.plans,
    required this.clock,
  });

  final AppState state;
  final List<PlanEntry> plans;
  final DateTime Function() clock;

  @override
  State<_WindowsHome> createState() => _WindowsHomeState();
}

class _WindowsHomeState extends State<_WindowsHome> {
  final _createKey = GlobalKey<_InlineHomeCreateState>();

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final plans = widget.plans;
    final now = widget.clock();
    final copy = CopyScope.of(context);
    final actions = PlannerInteractions(context);
    final overdue = <PlanEntry>[];
    final older = <PlanEntry>[];
    final pending = <PlanEntry>[];
    final done = <PlanEntry>[];
    final abandoned = <PlanEntry>[];
    final todayIds = {for (final plan in plans) plan.id};
    bool isOverdue(PlanEntry plan) => plan.isOverdueAt(now);
    for (final plan in plans) {
      switch (plan.status) {
        case PlanStatus.pending:
          (isOverdue(plan) ? overdue : pending).add(plan);
        case PlanStatus.completed:
          done.add(plan);
        case PlanStatus.abandoned:
          abandoned.add(plan);
      }
    }
    for (final plan in state.pendingPlannerItems(state.today)) {
      if (todayIds.contains(plan.id)) continue;
      if (isOverdue(plan)) {
        overdue.add(plan);
      } else if (plan.at.toLocal().isBefore(state.today)) {
        older.add(plan);
      }
    }
    Widget list(List<PlanEntry> entries) =>
        TodayPlanList(plans: entries, today: state.today, actions: actions);
    return LayoutBuilder(
      builder: (context, bounds) {
        final side = bounds.maxWidth < 580 ? 14.0 : 26.0;
        final wide = bounds.maxWidth >= 900;
        final summaryWidth = (bounds.maxWidth * 0.29).clamp(270.0, 330.0);
        final tasks = Column(
          key: const ValueKey('windows-home-today'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 2,
              spacing: 8,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Text(
                    copy.homeTaskSectionTitle,
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      MainShellScope.goTo(context, AppDestination.plans),
                  child: Text(copy.homeViewAll),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (pending.isNotEmpty || plans.isEmpty && overdue.isEmpty)
              _HomePlanGroup(
                key: const ValueKey('home-group-pending'),
                label: '今日待完成',
                count: pending.length,
                initiallyExpanded: true,
                child: list(pending),
              ),
            if (overdue.isNotEmpty)
              _HomePlanGroup(
                key: const ValueKey('home-group-overdue'),
                label: '已逾期 · 硬截止已过',
                count: overdue.length,
                initiallyExpanded: true,
                child: list(overdue),
              ),
            if (done.isNotEmpty)
              _HomePlanGroup(
                key: const ValueKey('home-group-completed'),
                label: '今日已完成',
                count: done.length,
                initiallyExpanded: true,
                child: list(done),
              ),
            if (abandoned.isNotEmpty)
              _HomePlanGroup(
                key: const ValueKey('home-group-abandoned'),
                label: '今日已放弃',
                count: abandoned.length,
                child: list(abandoned),
              ),
            if (older.isNotEmpty)
              _HomePlanGroup(
                key: const ValueKey('home-group-older'),
                label: '往期未完成',
                count: older.length,

                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OlderPlanBatchButton(
                      state: state,
                      plans: older,
                      clock: widget.clock,
                    ),
                    list(older),
                  ],
                ),
              ),
          ],
        );
        final summary = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DesktopTodaySummary(state: state),
            const SizedBox(height: 12),
            _InlineHomeCreate(
              key: _createKey,
              state: state,
              initialAt: DateTime(
                state.today.year,
                state.today.month,
                state.today.day,
                (now.hour + 1).clamp(0, 23),
              ),
            ),
          ],
        );
        return AppPage(
          padding: EdgeInsets.fromLTRB(side, 20, side, 28),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1376),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const GreetingHeader(compact: true),
                    const SizedBox(height: 20),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: tasks),
                          const SizedBox(width: 24),
                          SizedBox(width: summaryWidth, child: summary),
                        ],
                      )
                    else ...[
                      tasks,
                      const SizedBox(height: 16),
                      summary,
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HomePlanGroup extends StatelessWidget {
  const _HomePlanGroup({
    super.key,
    required this.label,
    required this.count,
    required this.child,
    this.initiallyExpanded = false,
  });

  final String label;
  final int count;
  final bool initiallyExpanded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExpansionTile(
      key: PageStorageKey(label),
      dense: true,
      minTileHeight: 38,
      visualDensity: VisualDensity.compact,
      tilePadding: const EdgeInsets.symmetric(horizontal: 4),
      childrenPadding: const EdgeInsets.only(bottom: 8),
      shape: const Border(),
      collapsedShape: const Border(),
      initiallyExpanded: initiallyExpanded,
      title: Text('$label · $count', style: theme.textTheme.titleSmall),
      children: [child],
    );
  }
}

class _InlineHomeCreate extends StatefulWidget {
  const _InlineHomeCreate({
    super.key,
    required this.state,
    required this.initialAt,
  });
  final AppState state;
  final DateTime initialAt;

  @override
  State<_InlineHomeCreate> createState() => _InlineHomeCreateState();
}

class _InlineHomeCreateState extends State<_InlineHomeCreate> {
  final _title = TextEditingController();
  final _titleFocus = FocusNode();
  late DateTime _at = widget.initialAt;
  bool _expanded = false;
  bool? _smart;
  PlanIntakeDraft? _draft;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _expanded = !_expanded);
    if (_expanded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _expanded && !PlannerInteractions.r2IntakeEnabled)
          _titleFocus.requestFocus();
      });
    } else {
      _titleFocus.unfocus();
    }
  }

  void _save(PlanEditorResult result) {
    final title = result.title.trim();
    if (title.isEmpty) {
      setState(() => _error = '请输入计划标题');
      _titleFocus.requestFocus();
      return;
    }
    final success = widget.state.addPlan(
      title: title,
      at: result.at,
      note: result.note,
      quadrant: result.quadrant,
      schedule: result.schedule,
      deadline: result.deadline,
      deadlineHasTime: result.deadlineHasTime,
    );
    if (!success) {
      setState(() {
        _title.text = title;
        _at = result.at;
        _error = '未能添加，草稿仍保留。';
      });
      return;
    }
    _title.clear();
    setState(() => _error = null);
    _titleFocus.requestFocus();
    showAppToast(context, CopyScope.of(context).planAddedToast);
  }

  Future<void> _pickDate() async {
    final value = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: DateTime(_at.year - 5),
      lastDate: DateTime(_at.year + 10, 12, 31),
    );
    if (value == null || !mounted) return;
    setState(
      () => _at = DateTime(
        value.year,
        value.month,
        value.day,
        _at.hour,
        _at.minute,
      ),
    );
  }

  Future<void> _pickTime() async {
    final value = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
    );
    if (value == null || !mounted) return;
    setState(
      () => _at = DateTime(
        _at.year,
        _at.month,
        _at.day,
        value.hour,
        value.minute,
      ),
    );
  }

  Future<void> _advanced() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => PlanEditorSheet(
      initialDay: _at,
      initialAt: _at,
      initialTitle: _title.text,
      onSubmit: _save,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const ValueKey('home-inline-create'),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_expanded)
            TextButton(
              key: const ValueKey('home-inline-toggle'),
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: _toggle,
              child: const Row(
                children: [
                  Expanded(child: Text('新建计划')),
                  Icon(Icons.expand_less_rounded, size: 18),
                ],
              ),
            )
          else
            Tooltip(
              message: '添加计划',
              child: OutlinedButton(
                key: const ValueKey('home-inline-toggle'),
                style: OutlinedButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: _toggle,
                child: Row(
                  children: [
                    const Icon(Icons.add_rounded, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '用一句话描述计划',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    const Icon(Icons.expand_more_rounded, size: 18),
                  ],
                ),
              ),
            ),
          if (_expanded && PlannerInteractions.r2IntakeEnabled)
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): _toggle,
              },
              child: PlanIntakePanel(
                key: const ValueKey('home-r2-intake'),
                desktopHome: true,
                autofocus: true,
                now: DateTime.now(),
                initiallySmart: _smart,
                initialDraft: _draft,
                context: {
                  PlanIntakeField.scheduleDate: DateUtils.dateOnly(_at),
                },
                onModeChanged: (value) => _smart = value,
                onDraftChanged: (draft) => _draft = draft,
                onInbox: (raw) async {
                  final ok = await widget.state.saveRawIntakeToInbox(raw);
                  if (ok) _smart = null;
                  if (ok && mounted) showAppToast(context, '原文已保存到收集箱');
                  return ok;
                },
                onCommit: (draft) async {
                  try {
                    final saved = await commitR2PlanDraft(widget.state, draft);
                    if (saved == null) return false;
                    _smart = null;
                    if (mounted) {
                      showAppToast(
                        context,
                        saved.effectiveReminderRules.isEmpty
                            ? '计划已保存'
                            : '计划及提醒已保存；需保持 FocusFlow 运行。',
                      );
                    }
                    return true;
                  } catch (_) {
                    return false;
                  }
                },
              ),
            )
          else if (_expanded)
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): _toggle,
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const ValueKey('home-inline-title'),
                    controller: _title,
                    focusNode: _titleFocus,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: '计划标题',
                      errorText: _error,
                    ),
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    onSubmitted: (_) => _save(
                      PlanEditorResult(title: _title.text, at: _at, note: ''),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton(
                        key: const ValueKey('home-inline-date'),
                        onPressed: _pickDate,
                        child: Text(DateLabels.monthDayWithWeekday(_at)),
                      ),
                      TextButton(
                        key: const ValueKey('home-inline-time'),
                        onPressed: _pickTime,
                        child: Text(DateLabels.time(_at)),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    alignment: WrapAlignment.end,
                    children: [
                      TextButton(
                        onPressed: _advanced,
                        child: const Text('更多设置'),
                      ),
                      FilledButton(
                        key: const ValueKey('home-inline-save'),
                        onPressed: () => _save(
                          PlanEditorResult(
                            title: _title.text,
                            at: _at,
                            note: '',
                          ),
                        ),
                        child: const Text('添加'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
