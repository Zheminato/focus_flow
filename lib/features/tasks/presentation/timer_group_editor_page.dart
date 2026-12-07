import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_theme.dart';
import '../../../shared/models/task_item.dart';
import '../../../shared/models/timer_group.dart';
import '../../../shared/utils/feedback.dart';
import '../../../shared/utils/timer_summary.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/round_back_button.dart';
import 'widgets/group_task_picker.dart';

/// 编辑器里的一行：同一个计时项可以在组里出现多次，
/// 所以每一行都带一个只在本页有效的 `uid`，拖拽排序不会串行。
class _EditorEntry {
  _EditorEntry({required this.uid, required this.task});

  final String uid;
  final TaskItem task;
}

/// 新建 / 编辑一个计时集。
///
/// 编辑的重点是「哪些计时项、按什么顺序」：拖拽调顺序、右侧移除、上方
/// 加号追加。已有的计时集名字默认是只读的，点一下才改名，避免一进来
/// 就被输入框抢走注意力；新建时才直接给输入框。
/// 计时项本身的时长在计时页改，这里只引用，不重复配置。
///
/// 同一个计时项可以重复添加：例如「数学 45 分钟」在一组里跑两轮。
class TimerGroupEditorPage extends StatefulWidget {
  const TimerGroupEditorPage({
    super.key,
    this.group,
    this.initialItems = const <TaskItem>[],
  });

  /// 为 null 表示新建
  final TimerGroup? group;
  final List<TaskItem> initialItems;

  @override
  State<TimerGroupEditorPage> createState() => _TimerGroupEditorPageState();
}

class _TimerGroupEditorPageState extends State<TimerGroupEditorPage> {
  late String _title = widget.group?.title ?? '';
  late final TextEditingController _nameController = TextEditingController(
    text: _title,
  );

  int _uidSeed = 0;
  late final List<_EditorEntry> _items = <_EditorEntry>[
    for (final TaskItem task in widget.initialItems)
      _EditorEntry(uid: '${_uidSeed++}', task: task),
  ];

  /// 编辑已有组时不自动展开改名输入框
  late bool _editingName;

  @override
  void initState() {
    super.initState();
    _editingName = widget.group == null;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final AppState state = AppScope.of(context);
    final AppPalette palette = AppPalette.of(context);

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: AppDimens.pageInsets,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const RoundBackButton(),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => _save(context, state, copy),
                    child: Text(copy.taskEditSubmit),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              PageHeader(
                title: widget.group == null
                    ? copy.groupEditorTitle
                    : copy.groupEditTitle,
              ),
              const SizedBox(height: 18),
              _buildNameField(context, copy, palette),
              const SizedBox(height: 20),
              Row(
                children: <Widget>[
                  Text(
                    copy.groupItemsLabel,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => _openPicker(context, state, copy),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(copy.groupAddItem),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: _items.isEmpty
                    ? Center(
                        child: Text(
                          copy.groupEmptyItems,
                          style: TextStyle(
                            fontSize: 13,
                            color: palette.textTertiary,
                          ),
                        ),
                      )
                    : ReorderableListView.builder(
                        buildDefaultDragHandles: false,
                        itemCount: _items.length,
                        onReorderItem: (int oldIndex, int newIndex) {
                          setState(() {
                            final _EditorEntry moved = _items.removeAt(
                              oldIndex,
                            );
                            _items.insert(newIndex, moved);
                          });
                        },
                        itemBuilder: (BuildContext context, int index) {
                          final _EditorEntry entry = _items[index];
                          return ReorderableDragStartListener(
                            key: ValueKey<String>(entry.uid),
                            index: index,
                            child: _EditorItemRow(
                              index: index + 1,
                              task: entry.task,
                              onRemove: () {
                                setState(() => _items.removeAt(index));
                              },
                            ),
                          );
                        },
                      ),
              ),
              if (widget.group != null) ...<Widget>[
                const SizedBox(height: 10),
                _buildDeleteAction(context, state, copy),
              ],
              const SizedBox(height: 8),
              // 底部留白：避免最后一项贴着屏幕边缘
              SizedBox(height: MediaQuery.viewPaddingOf(context).bottom + 8),
            ],
          ),
        ),
      ),
    );
  }

  /// 删除计时集：放在编辑器最下方，整宽按钮，语意明确
  ///
  /// 之前是一个灰色小字链接，混在页面里几乎看不见；删除是不可撤销的操作，
  /// 入口可以靠下，但必须一眼能认出来。
  Widget _buildDeleteAction(
    BuildContext context,
    AppState state,
    AppCopy copy,
  ) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: () => _confirmDelete(context, state, copy),
        icon: const Icon(Icons.delete_outline_rounded, size: 18),
        label: Text(copy.groupDeleteAction),
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.error,
          side: BorderSide(color: scheme.error.withValues(alpha: 0.45)),
          backgroundColor: scheme.error.withValues(alpha: 0.06),
          padding: const EdgeInsets.symmetric(vertical: 13),
          textStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildNameField(
    BuildContext context,
    AppCopy copy,
    AppPalette palette,
  ) {
    if (_editingName) {
      return TextField(
        controller: _nameController,
        autofocus: widget.group != null,
        textInputAction: TextInputAction.done,
        onSubmitted: (String value) {
          if (value.trim().isNotEmpty) {
            setState(() {
              _title = value.trim();
              _editingName = false;
            });
          }
        },
        decoration: InputDecoration(
          hintText: copy.groupNameHint,
          filled: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
      );
    }
    return InkWell(
      onTap: () => setState(() => _editingName = true),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                _title.isEmpty ? copy.groupNameHint : _title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  color: _title.isEmpty
                      ? palette.textTertiary
                      : palette.textPrimary,
                ),
              ),
            ),
            Icon(
              Icons.edit_outlined,
              size: 17,
              color: palette.textTertiary,
            ),
          ],
        ),
      ),
    );
  }

  void _save(BuildContext context, AppState state, AppCopy copy) {
    final String title =
        (_editingName ? _nameController.text : _title).trim();
    if (title.isEmpty) {
      showAppToast(context, copy.emptyInputHint);
      return;
    }
    final List<String> ids = _items
        .map((_EditorEntry entry) => entry.task.id)
        .toList(growable: false);
    final bool ok = widget.group == null
        ? state.addTimerGroup(title: title, taskIds: ids)
        : state.updateTimerGroup(
            widget.group!.id,
            title: title,
            taskIds: ids,
          );
    if (!ok) {
      return;
    }
    Navigator.of(context).pop();
    showAppToast(context, copy.groupSavedToast);
  }

  /// 从全部计时项里挑几项追加到末尾。
  ///
  /// 已经在组里的项也照样列出来：同一个计时项可以重复添加
  /// （例如「数学 45 分钟」跑两轮），要加几次就点几次。
  Future<void> _openPicker(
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
    if (picked == null || picked.isEmpty || !mounted) {
      return;
    }
    setState(() {
      for (final TaskItem task in picked) {
        _items.add(_EditorEntry(uid: '${_uidSeed++}', task: task));
      }
    });
  }

  Future<void> _confirmDelete(
    BuildContext context,
    AppState state,
    AppCopy copy,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(copy.groupDeleteTitle),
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
    if (confirmed != true || !context.mounted) {
      return;
    }
    if (state.deleteTimerGroup(widget.group!.id)) {
      Navigator.of(context).pop();
      showAppToast(context, copy.groupDeletedToast);
    }
  }
}

class _EditorItemRow extends StatelessWidget {
  const _EditorItemRow({
    required this.index,
    required this.task,
    required this.onRemove,
  });

  final int index;
  final TaskItem task;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    // 计时项与象限无关，配色统一跟随主题
    final Color accent = scheme.primary;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 8, right: 6),
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                '$index',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.drag_indicator_rounded,
              size: 16,
              color: palette.textTertiary,
            ),
          ],
        ),
        title: Text(
          task.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13.5),
        ),
        subtitle: Text(
          taskTimerSummary(copy, task.timerConfig),
          style: TextStyle(fontSize: 11, color: palette.textTertiary),
        ),
        trailing: IconButton(
          tooltip: copy.delete,
          icon: const Icon(Icons.close_rounded, size: 19),
          onPressed: onRemove,
        ),
      ),
    );
  }
}
