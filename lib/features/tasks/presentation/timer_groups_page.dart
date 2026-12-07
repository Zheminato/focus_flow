import 'dart:io';

import '../../../features/timer/presentation/widgets/focus_plan_picker.dart';
import '../../../shared/models/plan_entry.dart';
import '../../../shared/models/plan_focus_link.dart';

import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_theme.dart';
import '../../../features/timer/application/timer_controller.dart';
import '../../../features/timer/application/timer_scope.dart';
import '../../../shared/models/task_item.dart';
import '../../../shared/models/timer_group.dart';
import '../../../shared/utils/feedback.dart';
import '../../../shared/utils/timer_summary.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/round_back_button.dart';
import '../../../shared/widgets/selection_bar.dart';
import 'timer_group_editor_page.dart';
import 'widgets/group_task_picker.dart';

/// 计时集列表页：二级页面，从计时页右上角的圆钮进入。
///
/// 一张卡片就是一个计时集，卡片里按顺序列出它的计时项：
/// 每项可以单独「开始」，卡片底部也能「连续开始」把整组交给计时控制器
/// 一个接一个跑完（见 `TimerController.startGroup`）。
/// 卡片右上角是编辑（改顺序、增减项）与加号（往这一组追加计时项）。
///
/// 长按任意一张卡片进入多选，可以一次删掉几个计时集；
/// 删除只影响分组本身，里面的计时项都还在计时页。
class TimerGroupsPage extends StatefulWidget {
  const TimerGroupsPage({super.key});

  @override
  State<TimerGroupsPage> createState() => _TimerGroupsPageState();
}

class _TimerGroupsPageState extends State<TimerGroupsPage> {
  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};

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

  Future<void> _confirmDeleteSelected(AppState state, AppCopy copy) async {
    final List<String> ids = _selectedIds.toList(growable: false);
    if (ids.isEmpty) {
      _exitSelection();
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(copy.groupsDeleteSelectedTitle(ids.length)),
          content: Text(copy.groupsDeleteSelectedBody),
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
    final int removed = state.deleteTimerGroups(ids);
    _exitSelection();
    if (removed > 0 && mounted) {
      showAppToast(context, copy.groupsDeletedToast(removed));
    }
  }

  Future<void> _openEditor(TimerGroup? group) async {
    final AppState state = AppScope.of(context);
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => TimerGroupEditorPage(
          group: group,
          initialItems: group == null
              ? const <TaskItem>[]
              : state.tasksInGroup(group),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    // 建立依赖：跑组时每切一项都刷新高亮
    final TimerController timer = TimerScope.of(context);
    final List<TimerGroup> groups = state.timerGroups;

    final Set<String> liveIds = <String>{
      for (final TimerGroup group in groups) group.id,
    };
    final Set<String> selected = <String>{
      for (final String id in _selectedIds)
        if (liveIds.contains(id)) id,
    };
    final bool selectionActive = _selectionMode && selected.isNotEmpty;

    return Scaffold(
      body: AppPage(
        padding: const EdgeInsets.fromLTRB(
          AppDimens.pagePadding,
          8,
          AppDimens.pagePadding,
          AppDimens.pagePadding,
        ),
        children: <Widget>[
          const Align(
            alignment: Alignment.centerLeft,
            child: RoundBackButton(),
          ),
          const SizedBox(height: 16),
          PageHeader(title: copy.groupsTitle, subtitle: copy.groupsSubtitle),
          if (selectionActive) ...<Widget>[
            const SizedBox(height: 14),
            SelectionBar(
              countLabel: copy.groupsSelectedCount(selected.length),
              onDelete: () => _confirmDeleteSelected(state, copy),
              onCancel: _exitSelection,
            ),
          ],
          const SizedBox(height: 20),
          if (groups.isEmpty)
            EmptyState(
              icon: Icons.playlist_add_rounded,
              title: copy.groupsEmptyTitle,
              message: copy.groupsEmptyMessage,
            )
          else
            for (final TimerGroup group in groups)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _GroupCard(
                  group: group,
                  tasks: state.tasksInGroup(group),
                  timer: timer,
                  selectionMode: selectionActive,
                  selected: selected.contains(group.id),
                  onEdit: () => _openEditor(group),
                  onLongPress: () => _enterSelection(group.id),
                  onToggle: () => _toggleSelection(group.id),
                ),
              ),
          if (!selectionActive) ...<Widget>[
            const SizedBox(height: 4),
            _AddGroupCard(
              label: copy.groupsAddEntry,
              onTap: () => _openEditor(null),
            ),
          ],
        ],
      ),
    );
  }
}

/// 单个计时集卡片：标题行（右上编辑 + 加号）、成员行（每项一个开始）、底部连续开始。
class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.group,
    required this.tasks,
    required this.timer,
    required this.selectionMode,
    required this.selected,
    required this.onEdit,
    required this.onLongPress,
    required this.onToggle,
  });

  final TimerGroup group;
  final List<TaskItem> tasks;
  final TimerController timer;

  /// 多选模式：点整张卡切换勾选，隐藏编辑/加号/连续开始
  final bool selectionMode;
  final bool selected;
  final VoidCallback onEdit;
  final VoidCallback onLongPress;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);
    final AppState state = AppScope.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool isRunning = !selectionMode && timer.groupRunId == group.id;

    return AppCard(
      color: isRunning ? scheme.primary.withValues(alpha: 0.06) : null,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      onTap: selectionMode ? onToggle : null,
      onLongPress: selectionMode ? onToggle : onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (selectionMode) ...<Widget>[
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 22,
                  color: selected ? scheme.primary : palette.textTertiary,
                ),
                const SizedBox(width: 8),
              ] else
                Icon(
                  Icons.playlist_play_rounded,
                  size: 19,
                  color: isRunning ? scheme.primary : palette.textSecondary,
                ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  group.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: palette.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                copy.groupCount(tasks.length),
                style: TextStyle(fontSize: 11.5, color: palette.textTertiary),
              ),
              if (AppState.isSampleGroupId(group.id)) ...<Widget>[
                const SizedBox(width: 8),
                _SampleTag(label: copy.sampleBadge),
              ],
              if (!selectionMode) ...<Widget>[
                // 右上角的编辑：改名字、调顺序、增减计时项
                IconButton(
                  tooltip: copy.groupEditTitle,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.edit_outlined,
                    size: 19,
                    color: scheme.primary,
                  ),
                  onPressed: onEdit,
                ),
                // 右上角的加号：直接往这一组追加计时项，不弹新建表单
                IconButton(
                  tooltip: copy.groupAddItem,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.add_rounded,
                    size: 20,
                    color: scheme.primary,
                  ),
                  onPressed: () => _addItems(context, state, copy),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          if (tasks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                copy.groupEmptyItems,
                style: TextStyle(fontSize: 12, color: palette.textTertiary),
              ),
            )
          else
            for (int i = 0; i < tasks.length; i++)
              _GroupItemRow(
                index: i + 1,
                task: tasks[i],
                active: isRunning && timer.groupRunTaskId == tasks[i].id,
                interactive: !selectionMode,
                onStart: () => _startSingle(context, copy, tasks[i]),
              ),
          if (!selectionMode) ...<Widget>[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: [
                  if (Platform.isWindows)
                    TextButton.icon(
                      onPressed: () => _startLinkedGroup(context, state, copy),
                      icon: const Icon(Icons.link_rounded, size: 16),
                      label: const Text('关联计划开始'),
                    ),
                  FilledButton.icon(
                    onPressed: () => _startGroup(context, state, copy),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text(copy.groupStartAll),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 单项开始：只跑这一项，不进入连续执行
  void _startSingle(BuildContext context, AppCopy copy, TaskItem task) {
    if (timer.startForTask(task, task.timerConfig)) {
      showAppToast(context, copy.timerStart);
      return;
    }
    showAppToast(context, copy.timerTaskLockedToast);
  }

  /// 加号：多选几项追加到本组末尾，改完立刻保存。
  ///
  /// 已经在组里的项也留在候选里——一组里可以重复放同一个计时项
  /// （比如「数学 45 分钟」跑两轮），顺序由用户自己在编辑器里排。
  Future<void> _addItems(
    BuildContext context,
    AppState state,
    AppCopy copy,
  ) async {
    final List<TaskItem> candidates = state.tasks;
    if (candidates.isEmpty) {
      showAppToast(context, copy.tasksEmptyTitle);
      return;
    }
    final List<TaskItem>? picked = await showGroupTaskPicker(
      context,
      candidates: candidates,
      copy: copy,
    );
    if (picked == null || picked.isEmpty || !context.mounted) {
      return;
    }
    state.updateTimerGroup(
      group.id,
      taskIds: <String>[
        ...group.taskIds,
        ...picked.map((TaskItem task) => task.id),
      ],
    );
    showAppToast(context, copy.groupSavedToast);
  }

  Future<void> _startLinkedGroup(
    BuildContext context,
    AppState state,
    AppCopy copy,
  ) async {
    final selectedPlan = await showFocusPlanPicker(context, state);
    if (selectedPlan == null || !context.mounted) return;
    if (timer.isLocked) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('已有计时正在进行'),
          content: const Text('保留已经发生的有效专注，再开始新的计时集。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('结算并切换'),
            ),
          ],
        ),
      );
      if (confirm != true || !context.mounted) return;
    }
    final activePlan = state.planById(selectedPlan.id);
    if (activePlan == null ||
        activePlan.status != PlanStatus.pending ||
        activePlan.suppressed ||
        state.tasksInGroup(group).isEmpty) {
      showAppToast(context, '计划或计时集成员已变更，请重新选择。');
      return;
    }
    if (timer.isLocked) {
      timer.stopGroup();
      timer.finish();
    }
    _startGroup(
      context,
      state,
      copy,
      planLink: PlanFocusLink(
        planId: activePlan.id,
        titleSnapshot: activePlan.title,
      ),
    );
  }

  void _startGroup(
    BuildContext context,
    AppState state,
    AppCopy copy, {
    PlanFocusLink? planLink,
  }) {
    final List<TaskItem> items = state.tasksInGroup(group);
    if (items.isEmpty) {
      showAppToast(context, copy.groupEmptyItems);
      return;
    }
    final bool started = timer.startGroup(
      id: group.id,
      title: group.title,
      tasks: items,
      planLink: planLink,
    );
    if (!started) {
      showAppToast(context, copy.groupStartBlockedToast);
      return;
    }
    showAppToast(context, copy.timerStart);
    // 回到计时页，由顶部的运行条显示当前跑到第几项
    Navigator.of(context).maybePop();
  }
}

class _GroupItemRow extends StatelessWidget {
  const _GroupItemRow({
    required this.index,
    required this.task,
    required this.active,
    required this.interactive,
    required this.onStart,
  });

  final int index;
  final TaskItem task;
  final bool active;

  /// 多选模式下这一行只是展示，不响应点击
  final bool interactive;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    // 计时项与象限无关，配色统一跟随主题
    final Color accent = scheme.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: <Widget>[
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: active ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              '$index',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  taskTimerSummary(copy, task.timerConfig),
                  style: TextStyle(fontSize: 10.5, color: palette.textTertiary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          // 每个计时项都能单独开始
          if (interactive)
            InkWell(
              onTap: onStart,
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.play_arrow_rounded, size: 14, color: accent),
                    const SizedBox(width: 2),
                    Text(
                      copy.taskStartShort,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 示例内容的小角标（第一次安装写进来的那一组）
class _SampleTag extends StatelessWidget {
  const _SampleTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9.5,
          height: 1.2,
          fontWeight: FontWeight.w600,
          color: scheme.primary,
        ),
      ),
    );
  }
}

class _AddGroupCard extends StatelessWidget {
  const _AddGroupCard({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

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
              label,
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
