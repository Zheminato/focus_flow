import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/state/app_scope.dart';
import '../../../../app/state/app_state.dart';
import '../../../../app/theme/app_motion.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../features/timer/domain/timer_mode.dart';
import '../../../../shared/models/task_item.dart';
import '../../../../shared/models/tag.dart';
import '../../../../shared/models/task_timer_config.dart';
import '../../../../shared/utils/feedback.dart';
import '../../../../shared/widgets/motion.dart';
import '../../../../shared/widgets/tag_chips.dart';
import 'tag_manager_sheet.dart';
import 'template_strip.dart';

/// 编辑界面的提交结果。
@immutable
class TaskEditorResult {
  const TaskEditorResult({
    required this.title,
    required this.timerConfig,
    this.tagIds = const <String>[],
  });

  final String title;
  final TaskTimerConfig timerConfig;

  /// 选中的标签（V1.1.0）
  final List<String> tagIds;
}

/// 新增 / 编辑待办的统一弹窗。
///
/// 待办不带日期，也不属于任何象限：这里只有「叫什么、怎么计时」两件事。
/// 日程安排归计划页，四象限归计划，两边互不影响。
///
/// 新增与编辑共用同一套控件：差别只在初始值和标题文案，
/// 这样「新建时能配的项」和「编辑时能改的项」永远是一致的。
///
/// 计时模式切换后只显示该模式有意义的参数：
/// 正计时不显示时间设置，倒计时只显示一个时长，番茄钟显示五个参数。
class TaskEditorSheet extends StatefulWidget {
  const TaskEditorSheet({
    super.key,
    required this.onSubmit,
    this.initialTask,
    this.onDelete,
    this.onDuplicate,
    this.onArchive,
    this.onRestore,
    this.initialTitleText,
    this.initialConfig,
    this.heading,
    this.titleHint,
    this.submitLabel,
    this.showTags = true,
    this.showTemplates = true,
  });

  /// 有值即编辑模式
  final TaskItem? initialTask;

  final void Function(TaskEditorResult result) onSubmit;

  /// 编辑模式下删除这条待办（由调用方弹确认框）
  final VoidCallback? onDelete;

  /// 编辑模式下复制一条同样的待办
  final VoidCallback? onDuplicate;

  /// 编辑模式下把这条收进归档
  final VoidCallback? onArchive;

  /// 归档视图里把它恢复出来
  final VoidCallback? onRestore;

  /// 无 [initialTask] 时预填的名称（模板编辑用）
  final String? initialTitleText;

  /// 无 [initialTask] 时预填的计时参数（模板编辑用）
  final TaskTimerConfig? initialConfig;

  /// 覆盖标题 / 输入提示 / 提交按钮文案（模板编辑用）
  final String? heading;
  final String? titleHint;
  final String? submitLabel;

  /// 是否显示标签选择（模板没有标签）
  final bool showTags;

  /// 是否显示计时模板条（模板编辑时不需要再套模板）
  final bool showTemplates;

  @override
  State<TaskEditorSheet> createState() => _TaskEditorSheetState();
}

class _TaskEditorSheetState extends State<TaskEditorSheet> {
  late final TextEditingController _titleController = TextEditingController(
    text: widget.initialTask?.title ?? widget.initialTitleText ?? '',
  );

  late final TaskTimerConfig _initialConfig =
      widget.initialTask?.timerConfig ??
      widget.initialConfig ??
      const TaskTimerConfig();

  late TimerMode _mode = _initialConfig.mode;

  /// 选中的标签 id（V1.1.0）
  late final List<String> _tagIds = <String>[
    ...?widget.initialTask?.tagIds,
  ];

  late final TextEditingController _countdownController = _numberController(
    _initialConfig.countdownMinutes,
  );
  late final TextEditingController _focusController = _numberController(
    _initialConfig.focusMinutes,
  );
  late final TextEditingController _shortBreakController = _numberController(
    _initialConfig.shortBreakMinutes,
  );
  late final TextEditingController _longBreakController = _numberController(
    _initialConfig.longBreakMinutes,
  );
  late final TextEditingController _intervalController = _numberController(
    _initialConfig.longBreakInterval,
  );
  late final TextEditingController _roundsController = _numberController(
    _initialConfig.targetFocusRounds,
  );

  bool _titleInvalid = false;
  final Map<String, String> _numberErrors = <String, String>{};

  TextEditingController _numberController(int value) =>
      TextEditingController(text: '$value');

  List<TextEditingController> get _allControllers => <TextEditingController>[
    _titleController,
    _countdownController,
    _focusController,
    _shortBreakController,
    _longBreakController,
    _intervalController,
    _roundsController,
  ];

  @override
  void dispose() {
    for (final TextEditingController controller in _allControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  bool get _isEditing => widget.initialTask != null;

  /// 读一个数字字段并校验范围，失败时把错误信息记进 [_numberErrors]
  int? _readNumber(
    TextEditingController controller,
    String key,
    int min,
    int max,
    AppCopy copy,
  ) {
    final int? value = int.tryParse(controller.text.trim());
    if (value == null || value < min || value > max) {
      _numberErrors[key] = copy.taskEditorNumberInvalid(min, max);
      return null;
    }
    return value;
  }

  /// 从表单里收集参数；校验失败时返回 null（错误已经写进 [_numberErrors]）
  TaskTimerConfig? _collectConfig(AppCopy copy) {
    _numberErrors.clear();
    TaskTimerConfig config = _initialConfig.copyWith(mode: _mode);
    bool valid = true;

    if (_mode == TimerMode.countdown) {
      final int? minutes = _readNumber(
        _countdownController,
        'countdown',
        TaskTimerConfig.minMinutes,
        TaskTimerConfig.maxMinutes,
        copy,
      );
      valid = minutes != null;
      if (minutes != null) {
        config = config.copyWith(countdownMinutes: minutes);
      }
    } else if (_mode == TimerMode.pomodoro) {
      final int? focus = _readNumber(
        _focusController,
        'focus',
        TaskTimerConfig.minFocusMinutes,
        TaskTimerConfig.maxFocusMinutes,
        copy,
      );
      final int? shortBreak = _readNumber(
        _shortBreakController,
        'short',
        1,
        TaskTimerConfig.maxShortBreakMinutes,
        copy,
      );
      final int? longBreak = _readNumber(
        _longBreakController,
        'long',
        1,
        TaskTimerConfig.maxLongBreakMinutes,
        copy,
      );
      final int? interval = _readNumber(
        _intervalController,
        'interval',
        1,
        TaskTimerConfig.maxLongBreakInterval,
        copy,
      );
      final int? rounds = _readNumber(
        _roundsController,
        'rounds',
        1,
        TaskTimerConfig.maxTargetFocusRounds,
        copy,
      );
      valid =
          focus != null &&
          shortBreak != null &&
          longBreak != null &&
          interval != null &&
          rounds != null;
      if (valid) {
        config = config.copyWith(
          focusMinutes: focus,
          shortBreakMinutes: shortBreak,
          longBreakMinutes: longBreak,
          longBreakInterval: interval,
          targetFocusRounds: rounds,
        );
      }
    }

    return valid ? config : null;
  }

  void _submit() {
    final AppCopy copy = CopyScope.of(context);
    final String title = _titleController.text.trim();
    _titleInvalid = title.isEmpty;
    if (_titleInvalid) {
      setState(() {});
      return;
    }
    final TaskTimerConfig? config = _collectConfig(copy);
    if (config == null) {
      setState(() {});
      return;
    }
    widget.onSubmit(
      TaskEditorResult(
        title: title,
        timerConfig: config,
        tagIds: List<String>.of(_tagIds),
      ),
    );
    Navigator.of(context).pop();
  }

  /// 把当前表单的参数存成一个新模板
  Future<void> _saveAsTemplate() async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final TaskTimerConfig? config = _collectConfig(copy);
    if (config == null) {
      setState(() {});
      return;
    }
    final String name = _titleController.text.trim().isEmpty
        ? copy.templateSectionTitle
        : _titleController.text.trim();
    if (state.addTimerTemplate(name: name, config: config) != null) {
      showAppToast(context, copy.templateCreatedToast);
    }
  }

  /// 套用模板：把参数回填进各个输入框
  void _applyTemplate(TaskTimerConfig config) {
    setState(() {
      _mode = config.mode;
      _countdownController.text = '${config.countdownMinutes}';
      _focusController.text = '${config.focusMinutes}';
      _shortBreakController.text = '${config.shortBreakMinutes}';
      _longBreakController.text = '${config.longBreakMinutes}';
      _intervalController.text = '${config.longBreakInterval}';
      _roundsController.text = '${config.targetFocusRounds}';
      _numberErrors.clear();
    });
  }

  /// 就地新建一个标签并自动选中
  Future<void> _createTagInline() async {
    final String? id = await showCreateTagDialog(context, scope: TagScope.task);
    if (id == null || !mounted) {
      return;
    }
    setState(() => _tagIds.add(id));
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final AppCopy copy = CopyScope.of(context);
    final List<Tag> allTags = widget.showTags
        ? AppScope.of(context).taskTags
        : const <Tag>[];

    return MotionSheetIn(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  widget.heading ??
                      (_isEditing ? copy.taskEditTitle : copy.taskSheetTitle),
                  style: textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _titleController,
                  autofocus: !_isEditing,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  onChanged: (String value) {
                    if (_titleInvalid && value.trim().isNotEmpty) {
                      setState(() => _titleInvalid = false);
                    }
                  },
                  decoration: InputDecoration(
                    hintText: widget.titleHint ?? copy.taskSheetHint,
                    errorText: _titleInvalid ? copy.planTitleRequired : null,
                  ),
                ),
                if (widget.showTags) ...<Widget>[
                  const SizedBox(height: 16),
                  _SectionLabel(text: copy.tagLabelPrefix),
                  const SizedBox(height: 8),
                  TagChips(
                    tags: allTags,
                    selected: _tagIds,
                    onToggle: (String id) => setState(() {
                      if (!_tagIds.remove(id)) {
                        _tagIds.add(id);
                      }
                    }),
                    onCreate: _createTagInline,
                  ),
                ],
                if (widget.showTemplates) ...<Widget>[
                  const SizedBox(height: 18),
                  TemplateStrip(
                    onApply: _applyTemplate,
                    onSaveCurrent: _saveAsTemplate,
                  ),
                ],
                const SizedBox(height: 18),
                _SectionLabel(text: copy.taskEditorTimerSection),
                const SizedBox(height: 10),
                _ModePicker(
                  mode: _mode,
                  onChanged: (TimerMode mode) => setState(() => _mode = mode),
                ),
                if (_mode == TimerMode.countdown) ...<Widget>[
                  const SizedBox(height: 14),
                  _NumberField(
                    label: copy.taskEditorCountdownLabel,
                    controller: _countdownController,
                    unit: copy.taskEditorMinutesUnit,
                    error: _numberErrors['countdown'],
                    onChanged: () =>
                        setState(() => _numberErrors.remove('countdown')),
                  ),
                ],
                if (_mode == TimerMode.pomodoro) ...<Widget>[
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _NumberField(
                          label: copy.taskEditorFocusLabel,
                          controller: _focusController,
                          unit: copy.taskEditorMinutesUnit,
                          error: _numberErrors['focus'],
                          onChanged: () =>
                              setState(() => _numberErrors.remove('focus')),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _NumberField(
                          label: copy.taskEditorShortBreakLabel,
                          controller: _shortBreakController,
                          unit: copy.taskEditorMinutesUnit,
                          error: _numberErrors['short'],
                          onChanged: () =>
                              setState(() => _numberErrors.remove('short')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _NumberField(
                          label: copy.taskEditorLongBreakLabel,
                          controller: _longBreakController,
                          unit: copy.taskEditorMinutesUnit,
                          error: _numberErrors['long'],
                          onChanged: () =>
                              setState(() => _numberErrors.remove('long')),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _NumberField(
                          label: copy.taskEditorIntervalLabel,
                          controller: _intervalController,
                          unit: copy.taskEditorRoundsUnit,
                          error: _numberErrors['interval'],
                          onChanged: () =>
                              setState(() => _numberErrors.remove('interval')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _NumberField(
                          label: copy.taskEditorRoundsLabel,
                          controller: _roundsController,
                          unit: copy.taskEditorRoundsUnit,
                          error: _numberErrors['rounds'],
                          onChanged: () =>
                              setState(() => _numberErrors.remove('rounds')),
                        ),
                      ),
                      const Spacer(),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _submit,
                    child: Text(
                      widget.submitLabel ??
                          (_isEditing
                              ? copy.taskEditSubmit
                              : copy.taskSheetSubmit),
                    ),
                  ),
                ),
                if (_isEditing) ...<Widget>[
                  const SizedBox(height: 4),
                  Row(
                    children: <Widget>[
                      if (widget.onArchive != null)
                        TextButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            widget.onArchive!.call();
                          },
                          icon: const Icon(
                            Icons.inventory_2_outlined,
                            size: 15,
                          ),
                          label: Text(copy.tasksArchiveAction),
                        ),
                      if (widget.onRestore != null)
                        TextButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            widget.onRestore!.call();
                          },
                          icon: const Icon(Icons.unarchive_outlined, size: 15),
                          label: Text(copy.tasksRestoreAction),
                        ),
                      if (widget.onDuplicate != null)
                        TextButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            widget.onDuplicate!.call();
                          },
                          icon: const Icon(Icons.copy_rounded, size: 15),
                          label: Text(copy.taskDuplicate),
                        ),
                      const Spacer(),
                      if (widget.onDelete != null)
                        TextButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            widget.onDelete!.call();
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: Theme.of(context).colorScheme.error,
                          ),
                          icon: const Icon(Icons.delete_outline_rounded, size: 15),
                          label: Text(copy.delete),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.labelMedium?.copyWith(color: palette.textSecondary),
    );
  }
}

/// 计时模式三选一
class _ModePicker extends StatelessWidget {
  const _ModePicker({required this.mode, required this.onChanged});

  final TimerMode mode;
  final ValueChanged<TimerMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    return Row(
      children: <Widget>[
        for (final TimerMode item in TimerMode.values) ...<Widget>[
          if (item != TimerMode.values.first) const SizedBox(width: 8),
          Expanded(
            child: _ModeOption(
              label: switch (item) {
                TimerMode.stopwatch => copy.timerModeStopwatch,
                TimerMode.countdown => copy.timerModeCountdown,
                TimerMode.pomodoro => copy.timerModePomodoro,
              },
              selected: item == mode,
              onTap: () => onChanged(item),
            ),
          ),
        ],
      ],
    );
  }
}

class _ModeOption extends StatelessWidget {
  const _ModeOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: AppMotion.of(context, AppMotion.quick),
        curve: AppMotion.standard,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? scheme.primaryContainer : palette.cardSubtle,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? scheme.primary.withValues(alpha: 0.4)
                : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.2,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? scheme.onPrimaryContainer : palette.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.label,
    required this.controller,
    required this.unit,
    required this.onChanged,
    this.error,
  });

  final String label;
  final TextEditingController controller;
  final String unit;
  final String? error;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: palette.textTertiary),
        ),
        const SizedBox(height: 5),
        TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          onChanged: (_) => onChanged(),
          decoration: InputDecoration(
            isDense: true,
            suffixText: unit,
            errorText: error,
          ),
        ),
      ],
    );
  }
}

/// 标签多选：点一下加上，再点一下取消；末尾的加号就地新建
