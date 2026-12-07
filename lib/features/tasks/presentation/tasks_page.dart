import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/navigation/main_shell.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_theme.dart';
import '../../../features/timer/application/timer_controller.dart';
import '../../../features/timer/application/timer_scope.dart';
import '../../../features/statistics/presentation/widgets/stats_entry_button.dart';
import '../../../features/timer/presentation/widgets/timer_mini_bar.dart';
import '../../../shared/models/task_item.dart';
import '../../../shared/models/tag.dart';
import '../../../shared/utils/feedback.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/motion.dart';
import '../../../shared/widgets/selection_bar.dart';
import '../../sync/presentation/widgets/sync_quick_button.dart';
import '../application/task_query.dart';
import 'timer_groups_page.dart';
import 'widgets/task_card.dart';
import 'widgets/tag_manager_sheet.dart';
import 'widgets/task_editor_sheet.dart';
import '../../../shared/widgets/list_toolbar.dart';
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

  /// 搜索 / 标签筛选 / 排序 / 归档视图（V1.1.0）
  TaskQuery _query = const TaskQuery();
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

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
              final String? createdId = state.addTask(
                title: result.title,
                timerConfig: result.timerConfig,
              );
              if (createdId != null && result.tagIds.isNotEmpty) {
                state.setTaskTags(createdId, result.tagIds);
              }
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
            state.setTaskTags(task.id, result.tagIds);
            if (mounted) {
              showAppToast(context, copy.taskEditedToast);
            }
          },
          onDelete: task == null ? null : () => _confirmDeleteTask(task),
          onDuplicate: task == null
              ? null
              : () => _duplicateTask(state, task, copy),
          onArchive: task == null ? null : () => _setArchived(task, true),
          onRestore: task == null || !task.archived
              ? null
              : () => _setArchived(task, false),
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
    // 「最近使用」排序只看真正开始的这一次，点开编辑不算
    AppScope.of(context).touchTask(task.id);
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

  void _setArchived(TaskItem task, bool archived) {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    if (state.setTaskArchived(task.id, archived)) {
      showAppToast(
        context,
        archived ? copy.tasksArchivedToast : copy.tasksRestoredToast,
      );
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

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final List<TaskItem> tasks = state.queryTasks(_query);
    final List<Tag> tags = state.taskTags;
    final int archivedCount = state.archivedTasks.length;
    // 列表可能因为别处的删除而变短，勾选里只保留还存在的项
    final Set<String> liveIds = <String>{
      for (final TaskItem task in tasks) task.id,
    };
    final Set<String> selected = <String>{
      for (final String id in _selectedIds)
        if (liveIds.contains(id)) id,
    };
    final bool selectionActive = _selectionMode && selected.isNotEmpty;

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
                    const SyncQuickButton(),
                    const StatsEntryButton(),
                    const SizedBox(width: 8),
                    _GroupEntryButton(onTap: _openGroupsPage),
                    const SizedBox(width: 8),
                    _AddButton(onTap: () => _openTaskEditor()),
                  ],
                ],
              ),
            ),
            if (!selectionActive) ...<Widget>[
              const SizedBox(height: 16),
              ListToolbar(
                searchController: _searchController,
                searchHint: copy.tasksSearchHint,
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
                onSearch: (String value) =>
                    setState(() => _query = _query.copyWith(search: value)),
                onToggleTag: (String id) {
                  final Set<String> next = <String>{..._query.tagIds};
                  if (!next.remove(id)) {
                    next.add(id);
                  }
                  setState(
                    () => _query = _query.copyWith(
                      tagIds: next,
                      untaggedOnly: false,
                    ),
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
                  () => _query = _query.copyWith(
                    sort: TaskSortField.values[index],
                  ),
                ),
                onArchived: () => setState(
                  () => _query = _query.copyWith(archived: !_query.archived),
                ),
                onManageTags: () =>
                    showTagManagerSheet(context, scope: TagScope.task),
              ),
              if (_query.archived) ...<Widget>[
                const SizedBox(height: 12),
                AppCard(
                  showShadow: false,
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  color: palette.cardSubtle,
                  child: Row(
                    children: <Widget>[
                      Icon(
                        Icons.info_outline_rounded,
                        size: 15,
                        color: palette.textTertiary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          copy.tasksArchiveHint,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.35,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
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
                icon: _query.archived
                    ? Icons.inventory_2_outlined
                    : Icons.timer_outlined,
                title: _query.archived
                    ? copy.tasksArchivedEmpty
                    : (_query.hasFilter
                          ? copy.tasksFilterEmptyTitle
                          : copy.tasksEmptyTitle),
                message: _query.archived
                    ? copy.tasksArchiveHint
                    : (_query.hasFilter
                          ? copy.tasksFilterEmptyMessage
                          : copy.tasksEmptyMessage),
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
                      for (int i = 0; i < tasks.length; i++)
                        SizedBox(
                          width: width,
                          child: MotionListItem(
                            index: i,
                            child: TaskCard(
                              task: tasks[i],
                              tags: <Tag>[
                                for (final String tagId in tasks[i].tagIds)
                                  if (state.tagById(tagId) case final Tag t) t,
                              ],
                              isSample: AppState.isSampleTaskId(tasks[i].id),
                              selectionMode: selectionActive,
                              selected: selected.contains(tasks[i].id),
                              onStart: () => _startTask(tasks[i], copy),
                              onEdit: () => _openTaskEditor(task: tasks[i]),
                              onLongPress: () => _enterSelection(tasks[i].id),
                              onToggle: () => _toggleSelection(tasks[i].id),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            const SizedBox(height: 4),
            if (!selectionActive && !_query.archived)
              _AddTaskCard(onTap: () => _openTaskEditor()),
            // 给底部的迷你计时条留出滚动空间，别让最后一张卡被挡住
            const SizedBox(height: 76),
          ],
        ),
        Positioned(
          left: AppDimens.pagePadding,
          right: AppDimens.pagePadding,
          // MainShell 在手机上已经把内容区抬到导航栏（含手势区）之上，
          // 这里只需要留 12dp 呼吸位；再叠一次 viewPadding / 导航高度，
          // 计时条就会被抬到半空中。平板上没有底栏，才自行避让手势区。
          bottom:
              12 +
              (MainShellScope.hasBottomNavOf(context)
                  ? 0
                  : MediaQuery.viewPaddingOf(context).bottom),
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
