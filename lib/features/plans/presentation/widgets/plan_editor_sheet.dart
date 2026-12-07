import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/models/plan_reminder.dart';
import '../../../../shared/models/quadrant.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../r2/intake/plan_reminder_dialog.dart';
import '../../r2/recurrence/recurrence_engine.dart';
import 'series_rule_editor.dart';

@immutable
class PlanEditorResult {
  const PlanEditorResult({
    required this.title,
    required this.at,
    required this.note,
    this.quadrant = Quadrant.importantNotUrgent,
    this.schedule = PlanSchedule.single,
    this.deadline,
    this.deadlineHasTime = false,
    this.reminderRules,
    this.recurrence,
  });

  final String title;
  final DateTime at;
  final String note;
  final Quadrant quadrant;
  final PlanSchedule schedule;
  final DateTime? deadline;
  final bool deadlineHasTime;
  final List<PlanReminder>? reminderRules;
  final RecurrenceRule? recurrence;
}

/// The date on the calendar and a deadline are intentionally distinct.
class PlanEditorSheet extends StatefulWidget {
  const PlanEditorSheet({
    super.key,
    required this.initialDay,
    required this.onSubmit,
    this.initialPlan,
    this.tryCreate,
    this.tryUpdate,
    this.manageReminders = false,
    this.initialAt,
    this.initialTitle,
    this.onDelete,
    this.onStatus,
    this.onPostpone,
    this.onEditSeries,
    this.onFocusStart,
    this.editSeries = false,
    this.editSeriesFuture = false,
  });

  final DateTime initialDay;
  final PlanEntry? initialPlan;
  final DateTime? initialAt;
  final String? initialTitle;
  final ValueChanged<PlanEditorResult> onSubmit;
  final bool Function(PlanEditorResult)? tryCreate;
  final Future<bool> Function(PlanEditorResult)? tryUpdate;
  final bool manageReminders;
  final VoidCallback? onDelete;
  final Future<bool> Function(PlanStatus status)? onStatus;
  final Future<bool> Function()? onPostpone;
  final VoidCallback? onEditSeries;
  final Future<bool> Function()? onFocusStart;
  final bool editSeries;
  final bool editSeriesFuture;

  @override
  State<PlanEditorSheet> createState() => _PlanEditorSheetState();
}

class _PlanEditorSheetState extends State<PlanEditorSheet> {
  late final _title = TextEditingController(
    text: widget.initialPlan?.title ?? widget.initialTitle ?? '',
  );
  late final _note = TextEditingController(
    text: widget.initialPlan?.note ?? '',
  );
  late DateTime _at =
      widget.initialPlan?.at.toLocal() ??
      widget.initialAt?.toLocal() ??
      _defaultTime(widget.initialDay);
  late DateTime? _deadline = widget.initialPlan?.deadline?.toLocal();
  late PlanSchedule _schedule =
      widget.initialPlan?.schedule ?? PlanSchedule.single;
  late Quadrant _quadrant =
      widget.initialPlan?.quadrant ?? Quadrant.importantNotUrgent;
  RecurrenceRule? _editedRule;
  bool _titleInvalid = false;

  RecurrenceRule? get _seriesRule {
    if (!widget.editSeries) return null;
    final encoded = widget.initialPlan?.recurrenceSpec;
    try {
      return _editedRule ??
          (encoded == null
              ? RecurrenceRule(frequency: RecurrenceFrequency.daily)
              : RecurrenceRule.decode(encoded));
    } catch (_) {
      return null;
    }
  }

  Future<void> _editSeriesRule() async {
    final rule = _seriesRule;
    if (_busy || rule == null) return;
    final picked = await showSeriesRuleEditor(context, initial: rule, at: _at);
    if (!mounted || picked == null) return;
    setState(() {
      _editedRule = picked.rule;
      _at = picked.at;
      _saveError = null;
    });
  }

  String? _saveError;
  late bool _deadlineEnabled = _deadline != null;
  late bool _deadlineHasTime = widget.initialPlan?.deadlineHasTime ?? false;
  late final _originalRules =
      widget.initialPlan?.effectiveReminderRules.toList() ?? <PlanReminder>[];
  late final _rules = List<PlanReminder>.of(_originalRules);
  bool get _rulesDirty =>
      _rules.length != _originalRules.length ||
      _rules.asMap().entries.any(
        (entry) => entry.value != _originalRules[entry.key],
      );
  bool get _daily => _schedule == PlanSchedule.daily;
  bool _busy = false;

  bool get _isEditing => widget.initialPlan != null;
  bool get _occurrence => widget.initialPlan?.isOccurrence == true;
  bool get _formDirty =>
      _isEditing &&
      (_at != widget.initialPlan!.at.toLocal() ||
          _title.text != widget.initialPlan!.title ||
          _note.text != widget.initialPlan!.note ||
          _quadrant != widget.initialPlan!.quadrant ||
          (widget.manageReminders && _rulesDirty) ||
          _schedule != widget.initialPlan!.schedule ||
          (_deadlineEnabled ? _deadline : null) !=
              widget.initialPlan!.deadline?.toLocal() ||
          (_deadlineEnabled && _deadlineHasTime) !=
              widget.initialPlan!.deadlineHasTime);

  static DateTime _defaultTime(DateTime day) {
    final now = DateTime.now();
    return DateTime(
      day.year,
      day.month,
      day.day,
      DateUtils.isSameDay(day, now) ? (now.hour + 1).clamp(0, 23) : 9,
    );
  }

  static String _statusLabel(PlanStatus value) => switch (value) {
    PlanStatus.pending => '未完成',
    PlanStatus.completed => '已完成',
    PlanStatus.abandoned => '已放弃',
  };

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickQuadrant() async {
    final selected = await showDialog<Quadrant>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('选择四象限'),
        children: [
          for (final value in Quadrant.values)
            SimpleDialogOption(
              key: ValueKey('plan-quadrant-${value.name}'),
              onPressed: () => Navigator.of(context).pop(value),
              child: Row(
                children: [
                  Icon(value == _quadrant ? Icons.check_rounded : value.icon),
                  const SizedBox(width: 10),
                  Expanded(child: Text(value.label)),
                ],
              ),
            ),
        ],
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      _quadrant = selected;
      _saveError = null;
    });
  }

  Future<void> _pickDate({bool due = false}) async {
    final current = due ? (_deadline ?? _at) : _at;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(current.year - 5),
      lastDate: DateTime(current.year + 8),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (due) {
        _deadline = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _deadlineHasTime ? current.hour : 0,
          _deadlineHasTime ? current.minute : 0,
        );
      } else {
        _at = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _at.hour,
          _at.minute,
        );
      }
    });
  }

  Future<void> _pickTime({bool due = false}) async {
    final value = due ? (_deadline ?? _at) : _at;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        due && !_deadlineHasTime ? _at : value,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final time = DateTime(
        value.year,
        value.month,
        value.day,
        picked.hour,
        picked.minute,
      );
      if (due) {
        _deadline = time;
        _deadlineHasTime = true;
      } else {
        _at = time;
      }
    });
  }

  Future<void> _editReminder([int? index]) async {
    if (_busy) return;
    final selected = await showDialog<PlanReminder>(
      context: context,
      builder: (_) => PlanReminderDialog(
        now: DateTime.now(),
        hasDeadline: _deadlineEnabled && _deadline != null,
        scheduledAt: _at,
        deadlineAt: _deadlineEnabled
            ? PlanEntry.dueMoment(_deadline, _deadlineHasTime)
            : null,
        initial: index == null ? null : _rules[index],
      ),
    );
    if (selected == null || !mounted) return;
    if (_rules.contains(selected) &&
        (index == null || _rules[index] != selected)) {
      setState(() => _saveError = '已有相同的提醒。');
      return;
    }
    setState(() {
      _saveError = null;
      if (index == null) {
        _rules.add(selected);
      } else {
        _rules[index] = selected;
      }
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    final title = _title.text.trim();
    final due = _deadlineEnabled ? _deadline : null;
    _titleInvalid = title.isEmpty;
    if (_titleInvalid) {
      setState(() {});
      return;
    }
    if (widget.manageReminders &&
        due == null &&
        _rules.any((rule) => rule.basis == PlanReminderBasis.deadline)) {
      setState(() => _saveError = '缺少截止时间；请先设置截止或移除按截止提醒。');
      return;
    }
    final rule = _seriesRule;
    if (rule != null && RecurrenceEngine.validate(rule, _at) != null) {
      setState(() => _saveError = '开始日期或结束条件不符合规则，请打开重复规则并选择合法日期。');
      return;
    }
    final result = PlanEditorResult(
      title: title,
      at: _at,
      quadrant: _quadrant,
      note: _isEditing && _note.text == widget.initialPlan!.note
          ? _note.text
          : _note.text.trim(),
      schedule: _daily
          ? PlanSchedule.daily
          : (due == null ? PlanSchedule.single : PlanSchedule.deadline),
      deadline: due,
      deadlineHasTime: due != null && _deadlineHasTime,
      recurrence: _editedRule,
      reminderRules: widget.manageReminders && (!_isEditing || _rulesDirty)
          ? List.unmodifiable(_rules)
          : null,
    );
    if (!_isEditing) {
      final dueMoment = PlanEntry.dueMoment(due, result.deadlineHasTime);
      if (dueMoment != null && dueMoment.isBefore(result.at)) {
        setState(() => _saveError = '截止时间早于安排时间，请调整后再保存。');
        return;
      }
      if (widget.tryCreate case final create?) {
        if (!create(result)) {
          setState(() => _saveError = '未能保存计划，输入已保留，请检查后重试。');
          return;
        }
      } else {
        widget.onSubmit(result);
      }
    } else if (widget.tryUpdate case final update?) {
      setState(() {
        _busy = true;
        _saveError = null;
      });
      var saved = false;
      try {
        saved = await update(result);
      } catch (_) {
        // A rejected write never closes the editor or clears its draft.
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (!saved) _saveError = '此次未保存，编辑内容已保留。';
      });
      if (!saved) return;
    } else {
      widget.onSubmit(result);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _apply(Future<bool> Function() work) async {
    if (_busy || _formDirty) return;
    setState(() => _busy = true);
    try {
      if (await work() && mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _statusActions(BuildContext context, PlanStatus status) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final active = status == PlanStatus.pending;
    final enabled = !_busy && !_formDirty;
    return AppCard(
      showShadow: false,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_occurrence ? '本次状态' : '当前状态'}：${_statusLabel(status)}',
            style: theme.textTheme.labelLarge?.copyWith(
              color: switch (status) {
                PlanStatus.pending => palette.textPrimary,
                PlanStatus.completed => theme.colorScheme.primary,
                PlanStatus.abandoned => palette.textSecondary,
              },
            ),
          ),
          if (_formDirty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '请先保存编辑内容，再修改状态。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.textSecondary,
                ),
              ),
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 2,
            children: [
              if (widget.onStatus case final change?)
                OutlinedButton.icon(
                  key: const ValueKey('plan-action-completion'),
                  onPressed: enabled
                      ? () => _apply(
                          () => change(
                            active ? PlanStatus.completed : PlanStatus.pending,
                          ),
                        )
                      : null,
                  icon: Icon(
                    active ? Icons.check_rounded : Icons.restart_alt_rounded,
                    size: 17,
                  ),
                  label: Text(active ? '标记完成' : '恢复未完成'),
                ),
              if (active && widget.onFocusStart != null)
                OutlinedButton.icon(
                  key: const ValueKey('plan-action-focus'),
                  onPressed: enabled
                      ? () => _apply(widget.onFocusStart!)
                      : null,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('开始专注'),
                ),
              if (active && widget.onPostpone != null)
                OutlinedButton.icon(
                  key: const ValueKey('plan-action-postpone'),
                  onPressed: enabled ? () => _apply(widget.onPostpone!) : null,
                  icon: const Icon(Icons.event_repeat_rounded, size: 17),
                  label: const Text('顺延至下一天'),
                ),
              if (active && widget.onStatus != null)
                TextButton.icon(
                  key: const ValueKey('plan-action-abandon'),
                  onPressed: enabled
                      ? () =>
                            _apply(() => widget.onStatus!(PlanStatus.abandoned))
                      : null,
                  icon: const Icon(
                    Icons.remove_circle_outline_rounded,
                    size: 17,
                  ),
                  label: Text(_occurrence ? '放弃本次' : '放弃'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final theme = Theme.of(context);
    final copy = CopyScope.of(context);
    final deadline = _deadline;
    final overdue =
        deadline != null &&
        _deadlineEnabled &&
        (_deadlineHasTime
            ? _at.isAfter(deadline)
            : DateUtils.dateOnly(_at).isAfter(DateUtils.dateOnly(deadline)));
    final editableRepeat = !_occurrence && !widget.editSeries;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.editSeries
                      ? '编辑每日重复安排'
                      : _occurrence
                      ? '编辑本次计划'
                      : _isEditing
                      ? copy.planEditTitle
                      : copy.planSheetTitle,
                  style: theme.textTheme.titleLarge,
                ),
                if (widget.initialPlan case final plan?)
                  if (widget.onStatus != null || widget.onPostpone != null) ...[
                    const SizedBox(height: 10),
                    _statusActions(context, plan.status),
                  ],
                const SizedBox(height: 12),
                TextField(
                  controller: _title,
                  autofocus: !_isEditing && (widget.initialTitle ?? '').isEmpty,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  onChanged: (_) => setState(() => _titleInvalid = false),
                  decoration: InputDecoration(
                    hintText: copy.planSheetHint,
                    errorText: _titleInvalid ? copy.planTitleRequired : null,
                  ),
                ),
                const SizedBox(height: 11),
                AppCard(
                  padding: EdgeInsets.zero,
                  showShadow: false,
                  child: Column(
                    children: [
                      if (widget.editSeries && _seriesRule != null)
                        _PickerRow(
                          icon: Icons.repeat_rounded,
                          label: widget.editSeriesFuture
                              ? '本次及以后：重复规则'
                              : '全系列：重复规则',
                          value: seriesFrequencyText(_seriesRule!.frequency),
                          onTap: _editSeriesRule,
                        ),
                      if (editableRepeat)
                        SwitchListTile(
                          key: const ValueKey('plan-repeat-toggle'),
                          dense: true,
                          title: const Text('每天重复'),
                          value: _daily,
                          onChanged: (value) => setState(() {
                            _schedule = value
                                ? PlanSchedule.daily
                                : PlanSchedule.single;
                          }),
                        ),
                      Divider(height: 1, thickness: 1, color: palette.border),
                      _PickerRow(
                        icon: Icons.event_rounded,
                        label: !_occurrence && _daily ? '开始日期' : '安排日期',
                        value: DateLabels.monthDayWithWeekday(_at),
                        onTap: _pickDate,
                      ),
                      Divider(height: 1, thickness: 1, color: palette.border),
                      _PickerRow(
                        icon: Icons.schedule_rounded,
                        label: copy.planSheetTimeLabel,
                        value: DateLabels.time(_at),
                        onTap: _pickTime,
                      ),
                      Divider(height: 1, thickness: 1, color: palette.border),
                      _PickerRow(
                        key: const ValueKey('plan-quadrant-picker'),
                        icon: Icons.grid_view_rounded,
                        label: '象限',
                        value: _quadrant.label,
                        onTap: _busy ? null : _pickQuadrant,
                      ),
                      Divider(height: 1, thickness: 1, color: palette.border),
                      if (!_occurrence)
                        SwitchListTile(
                          key: const ValueKey('plan-deadline-toggle'),
                          dense: true,
                          title: const Text('设置截止'),
                          value: _deadlineEnabled,
                          onChanged: (value) => setState(() {
                            _deadlineEnabled = value;
                            if (value) _deadline ??= DateUtils.dateOnly(_at);
                          }),
                        ),
                      if (_deadlineEnabled && deadline != null) ...[
                        _PickerRow(
                          key: const ValueKey('plan-deadline-picker'),
                          icon: Icons.flag_outlined,
                          label: '截止日期',
                          value: DateLabels.monthDayWithWeekday(deadline),
                          onTap: _occurrence
                              ? null
                              : () => _pickDate(due: true),
                        ),
                        if (!_occurrence || _deadlineHasTime)
                          _PickerRow(
                            key: const ValueKey('plan-deadline-time'),
                            icon: Icons.schedule_rounded,
                            label: '截止时间',
                            value: _deadlineHasTime
                                ? DateLabels.time(deadline)
                                : '不限时间',
                            onTap: _occurrence
                                ? null
                                : () => _pickTime(due: true),
                          ),
                        if (!_occurrence && _deadlineHasTime)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              key: const ValueKey('plan-deadline-time-clear'),
                              onPressed: () => setState(() {
                                _deadlineHasTime = false;
                                _deadline = DateUtils.dateOnly(deadline);
                              }),
                              child: const Text('移除截止时间'),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
                if (overdue || _daily || _deadlineEnabled)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(5, 5, 5, 0),
                    child: Text(
                      overdue
                          ? '注意：安排时间晚于截止，调整安排不会更改截止。'
                          : _occurrence
                          ? '这里的编辑和状态只影响本次；要修改重复设置，请编辑重复规则。'
                          : _daily
                          ? '按当前重复规则生成；完成、放弃和跳过分别记录。'
                          : '安排日期可以改，截止不会跟着改变。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: overdue
                            ? theme.colorScheme.error
                            : palette.textSecondary,
                      ),
                    ),
                  ),
                const SizedBox(height: 11),
                TextField(
                  controller: _note,
                  maxLines: 2,
                  minLines: 1,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(hintText: copy.planSheetNoteHint),
                ),
                if (widget.manageReminders) ...[
                  const SizedBox(height: 11),
                  Text('提醒', style: theme.textTheme.titleSmall),
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    children: [
                      for (var i = 0; i < _rules.length; i++)
                        InputChip(
                          key: ValueKey('plan-reminder-rule-$i'),
                          label: Text(planReminderLabel(_rules[i])),
                          onPressed: _busy ? null : () => _editReminder(i),
                          onDeleted: _busy
                              ? null
                              : () => setState(() {
                                  _rules.removeAt(i);
                                  _saveError = null;
                                }),
                          deleteButtonTooltipMessage: '移除提醒',
                        ),
                      OutlinedButton.icon(
                        key: const ValueKey('plan-add-reminder'),
                        onPressed: _busy ? null : () => _editReminder(),
                        icon: const Icon(Icons.add_alert_outlined, size: 17),
                        label: const Text('添加提醒'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                if (_saveError case final error?) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      key: const ValueKey('plan-save-error'),
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(
                      _isEditing ? copy.planEditSubmit : copy.planSheetSubmit,
                    ),
                  ),
                ),
                if (widget.onDelete != null || widget.onEditSeries != null)
                  Wrap(
                    alignment: WrapAlignment.end,
                    children: [
                      if (widget.onEditSeries case final edit?)
                        TextButton.icon(
                          onPressed: _busy || _formDirty
                              ? null
                              : () {
                                  Navigator.of(context).pop();
                                  edit();
                                },
                          icon: const Icon(Icons.repeat_rounded, size: 16),
                          label: const Text('编辑重复规则'),
                        ),
                      if (widget.onDelete case final delete?)
                        TextButton.icon(
                          onPressed: _busy || _formDirty
                              ? null
                              : () {
                                  Navigator.of(context).pop();
                                  delete();
                                },
                          style: TextButton.styleFrom(
                            foregroundColor: palette.quadrantColor(0),
                          ),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 15,
                          ),
                          label: Text(_occurrence ? '删除本次' : copy.delete),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
  });
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Icon(icon, size: 17, color: palette.textSecondary),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(fontSize: 13, color: palette.textSecondary),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.textPrimary,
                ),
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 3),
              Icon(
                Icons.chevron_right_rounded,
                size: 17,
                color: palette.textTertiary,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
