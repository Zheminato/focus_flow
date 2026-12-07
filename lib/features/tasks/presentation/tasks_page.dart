import '../../../features/plans/presentation/widgets/planner_interactions.dart';
import '../../../features/timer/presentation/widgets/focus_plan_picker.dart';
import '../../../shared/models/task_timer_config.dart';


import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_theme.dart';
import '../../../features/timer/application/timer_controller.dart';
import '../../../features/timer/application/timer_scope.dart';
import '../../../features/timer/domain/timer_mode.dart';
import '../../../features/statistics/presentation/widgets/stats_entry_button.dart';
import '../../../features/timer/presentation/widgets/timer_mini_bar.dart';
import '../../../shared/models/task_item.dart';
import '../../../shared/utils/feedback.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/selection_bar.dart';
import 'timer_groups_page.dart';
import 'widgets/desktop_timer_workspace.dart';
import 'widgets/task_card.dart';
import 'widgets/task_editor_sheet.dart';
import 'widgets/timer_guide_card.dart';

/// 计时页：一份可以反复使用的计时清单。
///
/// 这里放的不是「今天要划掉的任务」，而是「高数 45 分钟」「英语 45 分钟」
/// 这样配好时长的科目——点一次就开始，想再来一遍就再点一次。
///
/// 与「计划」互不相关：计划管哪天几点做什么，这里管怎么专注。
class TasksPage extends StatefulWidget {
  const TasksPage({super.key});

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  /// 长按任意一张卡进入多选，再点其它卡继续勾选
  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};

  /// 计时集列表页：右上角第二个圆钮
  Future<void> _openGroupsPage() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => const TimerGroupsPage(),
      ),
    );
  }

  /// 新增或编辑计时项：共用同一个弹窗，只是初始值不同
  Future<void> _openTaskEditor({TaskItem? task}) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        return TaskEditorSheet(
          initialTask: task,
          onSubmit: (TaskEditorResult result) {
            if (task == null) {
              state.addTask(
                title: result.title,
                timerConfig: result.timerConfig,
              );
              if (mounted) {
                showAppToast(context, copy.taskAddedToast);
              }
              return;
            }
            // 编辑：保留 id，只覆盖用户改过的字段
            state.updateTask(
              task.id,
              title: result.title,
              timerConfig: result.timerConfig,
            );
            if (mounted) {
              showAppToast(context, copy.taskEditedToast);
            }
          },
          onDelete: task == null ? null : () => _confirmDeleteTask(task),
          onDuplicate: task == null
              ? null
              : () => _duplicateTask(state, task, copy),
        );
      },
    );
  }

  /// 按这一项保存的配置直接开始计时
  void _startTask(TaskItem task, AppCopy copy) {
    final TimerController? timer = TimerScope.maybeOf(context);
    if (timer == null) {
      return;
    }
    if (timer.startForTask(task, task.timerConfig)) {
      showAppToast(context, copy.timerStart);
      return;
    }
    // 已经有计时在跑：不能悄悄换掉，明确告诉用户先结束当前这次
    showAppToast(context, copy.timerTaskLockedToast);
  }

  /// 删除计时项：先确认，再同时解除计时器上的关联
  Future<void> _confirmDeleteTask(TaskItem task) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final TimerController? timer = TimerScope.maybeOf(context);

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(copy.taskDeleteTitle),
          content: Text(copy.taskDeleteMessage),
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
    if (state.deleteTask(task.id)) {
      // 关联的任务被删掉时只解除关联，正在跑的计时不受影响
      timer?.onTaskDeleted(task.id);
      showAppToast(context, copy.taskDeletedToast);
    }
  }

  void _duplicateTask(AppState state, TaskItem task, AppCopy copy) {
    if (state.duplicateTask(task.id) != null) {
      showAppToast(context, copy.taskAddedToast);
    }
  }

  // ---------------------------------------------------------------------------
  // 长按多选删除
  // ---------------------------------------------------------------------------

  void _enterSelection(String id) {
    setState(() {
      _selectionMode = true;
      _selectedIds
        ..clear()
        ..add(id);
    });
  }

  void _toggleSelection(String id) {
    setState(() {
      if (!_selectedIds.remove(id)) {
        _selectedIds.add(id);
      }
      // 一个都不剩就自动退出多选，不用再点一次「取消」
      if (_selectedIds.isEmpty) {
        _selectionMode = false;
      }
    });
  }

  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  Future<void> _confirmDeleteSelected(
    AppState state,
    AppCopy copy,
    List<String> ids,
  ) async {
    if (ids.isEmpty) {
      _exitSelection();
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(copy.tasksDeleteSelectedTitle(ids.length)),
          content: Text(copy.tasksDeleteSelectedBody),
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
    final int removed = state.deleteTasks(ids);
    // 被删掉的项如果正被计时器引用，只解除关联，不打断正在跑的这一次
    final TimerController? timer = TimerScope.maybeOf(context);
    for (final String id in ids) {
      timer?.onTaskDeleted(id);
    }
    _exitSelection();
    if (removed > 0 && mounted) {
      showAppToast(context, copy.tasksDeletedToast(removed));
    }
  }

  String? _desktopTaskId;
  TaskTimerConfig? _desktopFreeConfig;

  Widget _desktopPage(
    AppState state,
    AppCopy copy,
    List<TaskItem> tasks,
    Set<String> selected,
    bool selectionActive,
  ) {
    final timer = TimerScope.of(context);
    final palette = AppPalette.of(context);
    final theme = Theme.of(context);
    final currentId = timer.state.taskId;
    final staged = _desktopTaskId == null
        ? null
        : state.taskById(_desktopTaskId!);
    final task = timer.isLocked
        ? (currentId == null ? null : state.taskById(currentId))
        : _desktopFreeConfig != null
        ? null
        : staged ??
              (currentId == null ? null : state.taskById(currentId)) ??
              (tasks.isEmpty ? null : tasks.first);

    void choose(TaskItem item) {
      if (selectionActive) {
        _toggleSelection(item.id);
      } else if (timer.isLocked) {
        if (currentId != item.id) {
          showAppToast(context, copy.timerTaskLockedToast);
        }
      } else {
        setState(() {
          _desktopTaskId = item.id;
          _desktopFreeConfig = null;
        });
      }
    }

    Widget freeFocus() => Align(
      widthFactor: 1,
      alignment: AlignmentDirectional.centerStart,
      child: PopupMenuButton<TimerMode>(
        key: const ValueKey('desktop-timer-free-mode'),
        tooltip: '选择自由专注模式',
        enabled: !timer.isLocked && !selectionActive,
        onSelected: (mode) => setState(() {
          _desktopTaskId = null;
          _desktopFreeConfig = TaskTimerConfig(mode: mode);
        }),
        itemBuilder: (context) => const [
          PopupMenuItem(value: TimerMode.stopwatch, child: Text('自由正计时')),
          PopupMenuItem(
            value: TimerMode.countdown,
            child: Text('自由倒计时 · 25 分钟'),
          ),
          PopupMenuItem(
            value: TimerMode.pomodoro,
            child: Text('自由番茄钟 · 25 分钟'),
          ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.bolt_outlined,
                size: 17,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              const Text('自由专注'),
              const SizedBox(width: 4),
              const Icon(Icons.expand_more_rounded, size: 15),
            ],
          ),
        ),
      ),
    );

    Widget linkPlan() => TextButton.icon(
      key: const ValueKey('desktop-timer-associate-plan'),
      onPressed: selectionActive
          ? null
          : () async {
              final plan = await showFocusPlanPicker(context, state);
              if (!mounted || plan == null) return;
              await PlannerInteractions(context).startPlanFocus(plan);
            },
      icon: const Icon(Icons.link_rounded, size: 17),
      label: const Text('关联计划'),
    );

    Widget tools({bool compact = false}) => Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        const StatsEntryButton(),
        _GroupEntryButton(onTap: _openGroupsPage),
        if (compact) _AddButton(onTap: () => _openTaskEditor()),
      ],
    );
    Widget projectList({bool showAdd = true}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (timer.hasGroupRun) ...[
          const _GroupRunBanner(),
          const SizedBox(height: 9),
        ],
        if (selectionActive && selected.isEmpty)
          Row(
            children: [
              const Expanded(child: Text('选择要管理的计时项')),
              TextButton(onPressed: _exitSelection, child: Text(copy.cancel)),
            ],
          ),
        if (selectionActive && selected.isNotEmpty) ...[
          SelectionBar(
            countLabel: copy.tasksSelectedCount(selected.length),
            onDelete: () => _confirmDeleteSelected(
              state,
              copy,
              selected.toList(growable: false),
            ),
            onCancel: _exitSelection,
          ),
          const SizedBox(height: 9),
        ],
        if (tasks.isEmpty)
          EmptyState(
            icon: Icons.timer_outlined,
            title: copy.tasksEmptyTitle,
            message: copy.tasksEmptyMessage,
          )
        else
          for (final item in tasks)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: DesktopTimerTaskRow(
                task: item,
                selected: selectionActive
                    ? selected.contains(item.id)
                    : task?.id == item.id,
                running: timer.isLocked && currentId == item.id,
                isSample: AppState.isSampleTaskId(item.id),
                onTap: () => choose(item),
                onEdit: selectionActive
                    ? null
                    : () => _openTaskEditor(task: item),
                onLongPress: () => _enterSelection(item.id),
              ),
            ),
        if (!selectionActive && showAdd)
          Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: () => _openTaskEditor(),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: Text(copy.tasksAddEntry),
              ),
              if (tasks.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    _selectedIds.clear();
                    _selectionMode = true;
                  }),
                  child: const Text('多选'),
                ),
            ],
          ),
        if (state.shouldShowGuide && !selectionActive)
          Row(
            children: [
              Expanded(
                child: Text(
                  '选中计时项后点「开始专注」；「…」可编辑。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ),
              IconButton(
                tooltip: copy.guideDismiss,
                onPressed: state.dismissGuide,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 16),
              ),
            ],
          ),
      ],
    );

    return DesktopTimerWorkspace(
      task: task,
      freeConfig: _desktopFreeConfig,
      onStartTask: () {
        if (task != null) _startTask(task, copy);
      },
      list: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            copy.tasksTitle,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '可选择计时项，也可以自由专注。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(height: 19),
          Text('计时项', style: theme.textTheme.titleSmall),
          const SizedBox(height: 9),
          projectList(),
          if (!selectionActive)
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [freeFocus(), linkPlan()],
            ),
          const SizedBox(height: 8),
          Divider(color: palette.border),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _openGroupsPage,
              icon: const Icon(Icons.playlist_play_rounded, size: 18),
              label: const Text('管理计时集'),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: StatsEntryButton(showLabel: true),
          ),
        ],
      ),
      compactTools: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(copy.tasksTitle, style: theme.textTheme.titleLarge),
              tools(compact: true),
            ],
          ),
          const SizedBox(height: 6),
          Material(
            color: palette.card,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              key: const PageStorageKey('desktop-timer-project-drawer'),
              tilePadding: const EdgeInsets.symmetric(horizontal: 12),
              childrenPadding: const EdgeInsets.symmetric(horizontal: 9),
              title: const Text('选择计时项'),
              subtitle: task == null
                  ? null
                  : Text(
                      task.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 230),
                  child: SingleChildScrollView(
                    child: projectList(showAdd: false),
                  ),
                ),
              ],
            ),
          ),
          if (!selectionActive)
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [freeFocus(), linkPlan()],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final List<TaskItem> tasks = state.tasks;
    // 列表可能因为别处的删除而变短，勾选里只保留还存在的项
    final Set<String> liveIds = <String>{
      for (final TaskItem task in tasks) task.id,
    };
    final Set<String> selected = <String>{
      for (final String id in _selectedIds)
        if (liveIds.contains(id)) id,
    };
    final bool selectionActive = _selectionMode && selected.isNotEmpty;

    if (Theme.of(context).platform == TargetPlatform.windows)
      return _desktopPage(state, copy, tasks, selected, _selectionMode);

    return Stack(
      children: <Widget>[
        AppPage(
          children: <Widget>[
            PageHeader(
              title: copy.tasksTitle,
              subtitle: copy.tasksSubtitle,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (!selectionActive) ...<Widget>[
                    const StatsEntryButton(),
                    const SizedBox(width: 8),
                    _GroupEntryButton(onTap: _openGroupsPage),
                    const SizedBox(width: 8),
                    _AddButton(onTap: () => _openTaskEditor()),
                  ],
                ],
              ),
            ),
            // 首次使用的引导卡：只在新装机、还没有自己的计时项时出现
            if (state.shouldShowGuide) ...<Widget>[
              const SizedBox(height: 14),
              TimerGuideCard(onDismiss: state.dismissGuide),
            ],
            const _GroupRunBanner(),
            if (selectionActive) ...<Widget>[
              const SizedBox(height: 14),
              SelectionBar(
                countLabel: copy.tasksSelectedCount(selected.length),
                onDelete: () => _confirmDeleteSelected(
                  state,
                  copy,
                  selected.toList(growable: false),
                ),
                onCancel: _exitSelection,
              ),
            ],
            const SizedBox(height: 22),
            if (tasks.isEmpty)
              EmptyState(
                icon: Icons.timer_outlined,
                title: copy.tasksEmptyTitle,
                message: copy.tasksEmptyMessage,
              )
            else
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final bool twoColumns = constraints.maxWidth >= 820;
                  final double width = twoColumns
                      ? (constraints.maxWidth - 14) / 2
                      : constraints.maxWidth;
                  return Wrap(
                    spacing: 14,
                    runSpacing: 12,
                    children: <Widget>[
                      for (final TaskItem task in tasks)
                        SizedBox(
                          width: width,
                          child: TaskCard(
                            task: task,
                            isSample: AppState.isSampleTaskId(task.id),
                            selectionMode: selectionActive,
                            selected: selected.contains(task.id),
                            onStart: () => _startTask(task, copy),
                            onEdit: () => _openTaskEditor(task: task),
                            onLongPress: () => _enterSelection(task.id),
                            onToggle: () => _toggleSelection(task.id),
                          ),
                        ),
                    ],
                  );
                },
              ),
            const SizedBox(height: 4),
            if (!selectionActive) _AddTaskCard(onTap: () => _openTaskEditor()),
            // 给底部的迷你计时条留出滚动空间，别让最后一张卡被挡住
            const SizedBox(height: 76),
          ],
        ),
        Positioned(
          left: AppDimens.pagePadding,
          right: AppDimens.pagePadding,
          bottom: 88 + MediaQuery.viewPaddingOf(context).bottom,
          child: const TimerMiniBar(),
        ),
      ],
    );
  }
}

/// 页头右侧的圆形新建按钮
class _AddButton extends StatelessWidget {
  const _AddButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    return Semantics(
      button: true,
      label: CopyScope.of(context).taskSheetTitle,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: palette.card,
            shape: BoxShape.circle,
            border: Border.all(color: palette.border),
          ),
          child: Icon(
            Icons.add_rounded,
            size: 22,
            color: palette.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// 列表末尾的「新建计时项」入口
class _AddTaskCard extends StatelessWidget {
  const _AddTaskCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppCopy copy = CopyScope.of(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: palette.border, width: 1.2),
          color: palette.card.withValues(alpha: 0.45),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.add_rounded, size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            Text(
              copy.tasksAddEntry,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: scheme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 页头右侧的计时集入口（在新建按钮左边）
class _GroupEntryButton extends StatelessWidget {
  const _GroupEntryButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    return Semantics(
      button: true,
      label: CopyScope.of(context).groupsTitle,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: palette.card,
            shape: BoxShape.circle,
            border: Border.all(color: palette.border),
          ),
          child: Icon(
            Icons.playlist_play_rounded,
            size: 21,
            color: palette.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// 正在跑计时集时，计时页顶部的进度条。
///
/// 单独监听计时控制器，避免整页每秒跟着重绘。
class _GroupRunBanner extends StatelessWidget {
  const _GroupRunBanner();

  @override
  Widget build(BuildContext context) {
    final TimerController timer = TimerScope.of(context);

    return ListenableBuilder(
      listenable: timer,
      builder: (BuildContext context, Widget? child) {
        if (!timer.hasGroupRun) {
          return const SizedBox.shrink();
        }
        final AppPalette palette = AppPalette.of(context);
        final AppCopy copy = CopyScope.of(context);
        final ColorScheme scheme = Theme.of(context).colorScheme;
        final String? currentTitle = timer.state.taskTitle;

        return Padding(
          padding: const EdgeInsets.only(top: 18),
          child: AppCard(
            showShadow: false,
            color: scheme.primary.withValues(alpha: 0.08),
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.playlist_play_rounded,
                  size: 20,
                  color: scheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        copy.groupRunning(
                          timer.groupRunTitle ?? '',
                          timer.groupRunPosition,
                          timer.groupRunTotal,
                        ),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: palette.textPrimary,
                        ),
                      ),
                      if (currentTitle != null) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          currentTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                TextButton(
                  onPressed: timer.stopGroup,
                  child: Text(copy.groupExit),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
