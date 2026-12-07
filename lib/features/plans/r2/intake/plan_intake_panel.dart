import 'package:material_ui/material_ui.dart';

import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/models/plan_reminder.dart';
import '../../../../shared/models/quadrant.dart';
import 'natural_plan_parser.dart';
import '../../../reminders/r2/reminder_defaults.dart';
import 'plan_reminder_dialog.dart';
import 'smart_intake_preference.dart';

typedef _F = PlanIntakeField;

class PlanIntakePanel extends StatefulWidget {
  const PlanIntakePanel({
    super.key,
    required this.now,
    this.context = const {},
    this.initialText = '',
    this.initialDraft,
    this.initiallySmart,
    this.onDraftChanged,
    this.onCommit,
    this.modalTitle,
    this.onCancel,
    this.onInbox,
    this.onModeChanged,
    this.manualSupplement,
    this.busy = false,
    this.desktopHome = false,
    this.autofocus = false,
  });

  final DateTime now;
  final Map<PlanIntakeField, Object> context;
  final String initialText;
  final PlanIntakeDraft? initialDraft;
  final bool? initiallySmart;
  final ValueChanged<PlanIntakeDraft>? onDraftChanged;
  final Future<bool> Function(PlanIntakeDraft)? onCommit;
  final String? modalTitle;
  final VoidCallback? onCancel;
  final Future<bool> Function(String)? onInbox;
  final ValueChanged<bool>? onModeChanged;
  final Widget? manualSupplement;
  final bool busy;
  final bool desktopHome;
  final bool autofocus;

  @override
  State<PlanIntakePanel> createState() => _PlanIntakePanelState();
}

class _PlanIntakePanelState extends State<PlanIntakePanel> {
  late final TextEditingController _text;
  late bool _smart;
  late bool _modeResolved;
  late bool _recognitionAccepted;
  late String _raw;
  late PlanIntakeDraft _draft;
  final _manual = <_F, Object>{};
  final _dismissed = <_F>{};
  final _extraReminders = <PlanReminder>[];
  final _dismissedReminders = <PlanReminder>{};
  bool _working = false;
  bool _dialogOpen = false;
  bool _failed = false;
  bool _showMore = false;
  int? _defaultReminder;
  bool _cancelledDefault = false;
  bool _defaultLoading = true;
  bool get _showDefaultReminder =>
      !_defaultLoading &&
      !_cancelledDefault &&
      _defaultReminder != null &&
      _draft.allowsDefaultReminder;

  bool get _composing =>
      _text.value.isComposingRangeValid && !_text.value.composing.isCollapsed;
  bool get _disabled => widget.busy || _working || _composing;

  @override
  void initState() {
    super.initState();
    _modeResolved = widget.initiallySmart != null;
    _smart = widget.initiallySmart ?? true;
    _recognitionAccepted =
        (widget.initialDraft != null && !widget.initialDraft!.literalRaw) ||
        (_modeResolved && _smart);
    if (widget.initiallySmart == null) _loadSmartPreference();
    final restored = widget.initialDraft;
    _raw = restored?.rawText ?? widget.initialText;
    if (restored != null) {
      _dismissed.addAll(restored.dismissed);
      _extraReminders.addAll(restored.manualReminders);
      _dismissedReminders.addAll(restored.dismissedReminders);
      for (final entry in restored.fields.entries) {
        if (entry.value.source == PlanIntakeSource.manual) {
          _manual[entry.key] = entry.value.value;
        }
      }
    }
    _draft = _parse();
    _text = TextEditingController(text: _raw)..addListener(_listen);
    _cancelledDefault =
        restored?.defaultReminderResolved == true &&
        restored?.defaultReminderMinutes == null;
    _loadDefault();
  }

  @override
  void didUpdateWidget(covariant PlanIntakePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.now != oldWidget.now || widget.context != oldWidget.context) {
      _draft = _parse();
    }
  }

  @override
  void dispose() {
    _text.removeListener(_listen);
    _text.dispose();
    super.dispose();
  }

  Future<void> _loadSmartPreference() async {
    final smart = await R2SmartIntakePreference.read();
    if (!mounted) return;
    setState(() {
      _modeResolved = true;
      _smart = smart;
      if (smart) _recognitionAccepted = true;
      _draft = _parse();
    });
  }

  Future<void> _loadDefault() async {
    final stored = await R2ReminderDefaults.read();
    if (!mounted) return;
    setState(() {
      _defaultReminder = stored;
      _defaultLoading = false;
      _draft = _parse();
    });
  }

  PlanIntakeDraft _parse() {
    final draft = const NaturalPlanParser()
        .parse(
          _recognitionAccepted ? _raw : '',
          now: widget.now,
          context: widget.context,
          manual: _manual,
          dismissed: _dismissed,
          dismissedReminders: _dismissedReminders,
        )
        .withAdditionalReminders(_extraReminders)
        .withDefaultReminder(_cancelledDefault ? null : _defaultReminder);
    return _recognitionAccepted ? draft : draft.withLiteralRawText(_raw);
  }

  void _listen() {
    if (_composing || _text.text == _raw) {
      setState(() {});
      return;
    }
    _raw = _text.text;
    _refresh();
  }

  void _refresh() {
    setState(() {
      _draft = _parse();
      _failed = false;
    });
    widget.onDraftChanged?.call(_draft);
  }

  void _dismiss(_F f) {
    final removed = [
      f,
      if (f == _F.repeat) ...[_F.repeatUntil, _F.repeatCount],
      if (f == _F.deadlineDate) _F.deadlineTime,
    ];
    for (final field in removed) {
      _manual.remove(field);
      _dismissed.add(field);
    }
    _refresh();
  }

  Future<void> _edit(_F f) async {
    if (_disabled || _dialogOpen) return;
    _dialogOpen = true;
    final current = _draft.fields[f]?.value;
    Object? value;
    try {
      if (f == _F.scheduleDate || f == _F.deadlineDate || f == _F.repeatUntil) {
        value = await showDatePicker(
          context: context,
          initialDate:
              current as DateTime? ??
              _draft.value<DateTime>(_F.scheduleDate) ??
              widget.now.toLocal(),
          firstDate: DateTime(1),
          lastDate: DateTime(9999, 12, 31),
          helpText: _label(f),
        );
      } else if (f == _F.scheduleTime || f == _F.deadlineTime) {
        final now = widget.now.toLocal();
        final minutes = current as int? ?? now.hour * 60 + now.minute;
        final picked = await showTimePicker(
          context: context,
          helpText: _label(f),
          initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
        );
        if (picked != null) value = picked.hour * 60 + picked.minute;
      } else if (f == _F.quadrant) {
        final selected = current as Quadrant? ?? Quadrant.importantNotUrgent;
        value = await showDialog<Quadrant>(
          context: context,
          builder: (dialog) => SimpleDialog(
            title: const Text('选择四象限'),
            children: [
              for (final choice in Quadrant.values)
                SimpleDialogOption(
                  key: ValueKey('intake-quadrant-${choice.name}'),
                  onPressed: () => Navigator.of(dialog).pop(choice),
                  child: Row(
                    children: [
                      Icon(choice.icon, size: 18),
                      const SizedBox(width: 10),
                      Expanded(child: Text(choice.label)),
                      if (selected == choice)
                        const Icon(Icons.check_rounded, size: 18),
                    ],
                  ),
                ),
            ],
          ),
        );
      } else {
        value = await showDialog<Object>(
          context: context,
          builder: (_) =>
              _InputDialog(field: f, current: current, now: widget.now),
        );
      }
    } finally {
      _dialogOpen = false;
    }
    if (!mounted || value == null) return;
    _dismissed.remove(f);
    _manual[f] = value;
    if (f == _F.repeatUntil || f == _F.repeatCount) {
      final other = f == _F.repeatUntil ? _F.repeatCount : _F.repeatUntil;
      _manual.remove(other);
      _dismissed.add(other);
    }
    _refresh();
  }

  void _chooseLawfulStart(DateTime day) {
    if (_disabled || _dialogOpen || !_draft.legalStartDates.contains(day))
      return;
    _manual[_F.scheduleDate] = day;
    _dismissed.remove(_F.scheduleDate);
    _refresh();
  }

  Future<void> _attempt({required bool inbox}) async {
    if (_disabled || _dialogOpen) return;
    final commit = widget.onCommit;
    final store = widget.onInbox;
    final draft = _draft;
    if (inbox
        ? store == null || draft.rawText.trim().isEmpty
        : commit == null || !draft.canSubmit) {
      return;
    }
    setState(() {
      _working = true;
      _failed = false;
    });
    var success = false;
    try {
      success = inbox ? await store!(draft.rawText) : await commit!(draft);
    } catch (_) {
      success = false;
    }
    if (!mounted) return;
    if (success) {
      _manual.clear();
      _dismissed.clear();
      _extraReminders.clear();
      _dismissedReminders.clear();
      _cancelledDefault = false;
      _raw = '';
      _text.clear();
      _refresh();
    }
    setState(() {
      _working = false;
      _failed = !success;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_modeResolved) return const SizedBox.shrink();
    final fields = <_F>[
      _F.title,
      _F.scheduleDate,
      _F.scheduleTime,
      _F.deadlineDate,
      _F.deadlineTime,
      _F.repeat,
      if (_draft.fields.containsKey(_F.repeat) ||
          _draft.fields.containsKey(_F.repeatUntil) ||
          _draft.fields.containsKey(_F.repeatCount)) ...[
        _F.repeatUntil,
        _F.repeatCount,
      ],
      _F.reminderMinutes,
      _F.quadrant,
    ];
    final theme = Theme.of(context);
    final panel = FocusTraversalGroup(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.modalTitle case final title?) ...[
            Text(title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
          ],
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: true, label: Text('智能录入')),
                ButtonSegment(value: false, label: Text('手动配置')),
              ],
              selected: {_smart},
              onSelectionChanged: _disabled
                  ? null
                  : (values) {
                      _smart = values.single;
                      if (_smart) _recognitionAccepted = true;
                      _refresh();
                      widget.onModeChanged?.call(_smart);
                    },
            ),
          ),
          const SizedBox(height: 12),
          if (_smart)
            TextField(
              key: const ValueKey('intake-raw'),
              autofocus: widget.autofocus,
              controller: _text,
              enabled: !_working && !widget.busy,
              minLines: 1,
              maxLines: 3,
              decoration: widget.desktopHome
                  ? InputDecoration(
                      hintText: '用一句话描述计划',
                      isDense: true,
                      filled: false,
                      contentPadding: const EdgeInsets.all(12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    )
                  : const InputDecoration(
                      labelText: '用一句话描述计划',
                      border: OutlineInputBorder(),
                    ),
            )
          else if (_raw.isNotEmpty)
            Text('录入原文：$_raw', key: const ValueKey('intake-preserved-text')),
          const SizedBox(height: 8),
          if (!widget.desktopHome && _smart && _draft.title.isNotEmpty)
            Text(
              _draft.title,
              key: const ValueKey('intake-preview-title'),
              style: theme.textTheme.titleSmall,
            ),
          if (widget.desktopHome)
            _homeFields(context, fields)
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in fields) _chip(f),
                for (final extra in _draft.additionalReminders)
                  InputChip(
                    label: Text(planReminderLabel(extra)),
                    onPressed: _disabled ? null : () => _editReminder(extra),
                    deleteButtonTooltipMessage: '移除提醒',
                    onDeleted: _disabled
                        ? null
                        : () {
                            _removeReminder(extra);
                          },
                  ),
                ActionChip(
                  key: const ValueKey('intake-add-reminder-rule'),
                  avatar: const Icon(Icons.add, size: 16),
                  label: const Text('添加提醒'),
                  onPressed: _disabled ? null : () => _editReminder(),
                ),
              ],
            ),
          if (_showDefaultReminder)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: InputChip(
                key: const ValueKey('intake-default-reminder'),
                label: Text(
                  '默认 · ${planReminderLabel(PlanReminder.scheduled(_defaultReminder!))}',
                ),
                deleteButtonTooltipMessage: '仅取消本次默认提醒',
                onDeleted: _disabled
                    ? null
                    : () {
                        _cancelledDefault = true;
                        _refresh();
                      },
              ),
            ),
          if (widget.manualSupplement != null)
            Offstage(
              offstage: _smart,
              child: ExcludeFocus(
                excluding: _smart,
                child: widget.manualSupplement!,
              ),
            ),
          if (_draft.missing.isNotEmpty &&
              (!widget.desktopHome || _raw.isNotEmpty))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '待补充：${_draft.missing.map(_label).join('、')}',
                key: const ValueKey('intake-missing'),
                style: widget.desktopHome
                    ? theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      )
                    : null,
              ),
            ),
          for (final issue in _draft.issues)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  issue.message,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                if (issue.field != null &&
                    [
                      _F.deadlineDate,
                      _F.deadlineTime,
                      _F.repeat,
                      _F.repeatUntil,
                      _F.repeatCount,
                      _F.reminderMinutes,
                    ].contains(issue.field))
                  TextButton(
                    onPressed: _disabled ? null : () => _dismiss(issue.field!),
                    child: Text('取消识别：${_label(issue.field!)}'),
                  ),
              ],
            ),
          if (_draft.legalStartDates.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                key: const ValueKey('intake-legal-starts'),
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('可选起始日'),
                  for (final day in _draft.legalStartDates)
                    ActionChip(
                      key: ValueKey(
                        'intake-start-option-${day.year}-${day.month}-${day.day}',
                      ),
                      label: Text(_display(_F.scheduleDate, day)),
                      onPressed: _disabled
                          ? null
                          : () => _chooseLawfulStart(day),
                    ),
                ],
              ),
            ),
          if (_needsReminderDeadline)
            Text(
              '请设置截止日期，或移除按截止提醒。',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          if (_failed)
            Text(
              '未保存，已保留草稿。',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          const SizedBox(height: 8),
          if (widget.desktopHome)
            Divider(color: theme.colorScheme.outlineVariant),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              if (widget.onCancel case final cancel?)
                TextButton(
                  key: const ValueKey('intake-cancel'),
                  onPressed: _disabled || _dialogOpen ? null : cancel,
                  child: const Text('取消'),
                ),
              if (widget.onInbox != null && _draft.rawText.trim().isNotEmpty)
                TextButton(
                  key: const ValueKey('intake-inbox'),
                  onPressed: _disabled ? null : () => _attempt(inbox: true),
                  child: const Text('存入收集箱'),
                ),
              if (widget.onCommit != null)
                FilledButton(
                  key: const ValueKey('intake-commit'),
                  onPressed: _disabled || _defaultLoading || !_draft.canSubmit
                      ? null
                      : () => _attempt(inbox: false),
                  child: Text(_working ? '处理中…' : '创建计划'),
                ),
            ],
          ),
        ],
      ),
    );
    return widget.onCancel == null
        ? panel
        : PopScope<void>(canPop: !_working && !widget.busy, child: panel);
  }

  Widget _homeFields(BuildContext context, List<_F> fields) {
    final deadlineVisible =
        !_smart ||
        _showMore ||
        _draft.fields.containsKey(_F.deadlineDate) ||
        _draft.fields.containsKey(_F.deadlineTime);
    final optional = fields.where(
      (field) =>
          field != _F.title &&
          field != _F.scheduleDate &&
          field != _F.scheduleTime &&
          field != _F.deadlineDate &&
          field != _F.deadlineTime &&
          (!_smart || _showMore || _draft.fields.containsKey(field)),
    );
    final showExtras = !_smart || _showMore;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_smart || _draft.title.isNotEmpty) ...[
          _homeField(
            context,
            _F.title,
            Icons.edit_outlined,
            valueKey: const ValueKey('intake-preview-title'),
          ),
          const SizedBox(height: 10),
        ],
        _homeDateTime(context, _F.scheduleDate, _F.scheduleTime),
        if (deadlineVisible) ...[
          const SizedBox(height: 10),
          _homeDateTime(context, _F.deadlineDate, _F.deadlineTime),
        ],
        if (optional.isNotEmpty ||
            _draft.additionalReminders.isNotEmpty ||
            showExtras) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final field in optional) _chip(field),
              for (final rule in _draft.additionalReminders)
                InputChip(
                  label: Text(planReminderLabel(rule)),
                  onPressed: _disabled ? null : () => _editReminder(rule),
                  onDeleted: _disabled
                      ? null
                      : () {
                          _removeReminder(rule);
                        },
                ),
              if (showExtras)
                ActionChip(
                  key: const ValueKey('intake-add-reminder-rule'),
                  avatar: const Icon(Icons.add, size: 15),
                  label: const Text('添加提醒'),
                  onPressed: _disabled ? null : () => _editReminder(),
                ),
            ],
          ),
        ],
        if (_smart)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('intake-home-more'),
              icon: Icon(
                _showMore ? Icons.expand_less : Icons.expand_more,
                size: 16,
              ),
              label: Text(_showMore ? '收起计划设置' : '更多计划设置'),
              onPressed: _disabled
                  ? null
                  : () => setState(() => _showMore = !_showMore),
            ),
          ),
      ],
    );
  }

  Widget _homeDateTime(BuildContext context, _F date, _F time) => LayoutBuilder(
    builder: (context, limits) {
      final day = _homeField(context, date, Icons.calendar_today_outlined);
      final clock = _homeField(context, time, Icons.schedule_outlined);
      return limits.maxWidth < 238
          ? Column(children: [day, const SizedBox(height: 8), clock])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: day),
                const SizedBox(width: 8),
                Expanded(child: clock),
              ],
            );
    },
  );

  Widget _homeField(
    BuildContext context,
    _F field,
    IconData icon, {
    Key? valueKey,
  }) {
    final colors = Theme.of(context).colorScheme;
    final candidate = _draft.fields[field];
    final description = switch (candidate?.source) {
      PlanIntakeSource.context => '来自当前页面',
      PlanIntakeSource.suggested => '待确认',
      PlanIntakeSource.inherited => '沿用安排日期',
      _ => null,
    };
    final hasValue = candidate != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_label(field), style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 4),
        Container(
          key: ValueKey('intake-field-${field.name}'),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: description == null
                      ? _label(field)
                      : '${_label(field)} · $description',
                  child: TextButton(
                    style: TextButton.styleFrom(
                      alignment: AlignmentDirectional.centerStart,
                      foregroundColor: hasValue
                          ? colors.onSurface
                          : colors.onSurfaceVariant,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      minimumSize: const Size(0, 37),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _disabled ? null : () => _edit(field),
                    child: Text(
                      hasValue ? _display(field, candidate.value) : '请选择',
                      key: valueKey,
                      softWrap: true,
                    ),
                  ),
                ),
              ),
              if (hasValue)
                IconButton(
                  tooltip: '取消识别：${_label(field)}',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 15),
                  onPressed: _disabled ? null : () => _dismiss(field),
                )
              else
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Icon(icon, size: 15, color: colors.onSurfaceVariant),
                ),
            ],
          ),
        ),
        if (description != null &&
            candidate?.source == PlanIntakeSource.suggested)
          Text(description, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }

  bool get _needsReminderDeadline =>
      !_draft.fields.containsKey(_F.deadlineDate) &&
      _draft.additionalReminders.any(
        (r) => r.basis == PlanReminderBasis.deadline,
      );

  void _removeReminder(PlanReminder rule) {
    _extraReminders.remove(rule);
    if (_draft.parsedReminders.containsKey(rule)) _dismissedReminders.add(rule);
    _refresh();
  }

  DateTime? _dateAndMinutes(_F dayField, _F minuteField, {bool due = false}) {
    final date = _draft.value<DateTime>(dayField);
    final minutes = _draft.value<int>(minuteField);
    if (date == null) return null;
    if (minutes == null) return due ? PlanEntry.dueMoment(date, false) : null;
    return DateTime(
      date.year,
      date.month,
      date.day,
      minutes ~/ 60,
      minutes % 60,
    );
  }

  Future<void> _editReminder([PlanReminder? previous]) async {
    if (_disabled || _dialogOpen) return;
    _dialogOpen = true;
    PlanReminder? selected;
    try {
      selected = await showDialog<PlanReminder>(
        context: context,
        builder: (_) => PlanReminderDialog(
          initial: previous,
          now: widget.now,
          hasDeadline: _draft.fields.containsKey(_F.deadlineDate),
          scheduledAt: _dateAndMinutes(_F.scheduleDate, _F.scheduleTime),
          deadlineAt: _dateAndMinutes(
            _F.deadlineDate,
            _F.deadlineTime,
            due: true,
          ),
        ),
      );
    } finally {
      _dialogOpen = false;
    }
    if (!mounted || selected == null) return;
    final index = previous == null ? -1 : _extraReminders.indexOf(previous);
    if (_draft.additionalReminders.contains(selected) && selected != previous) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(const SnackBar(content: Text('已添加相同的提醒。')));
      return;
    }
    if (previous != null && _draft.parsedReminders.containsKey(previous)) {
      _dismissedReminders.add(previous);
    }
    if (index < 0) {
      _extraReminders.add(selected);
    } else {
      _extraReminders[index] = selected;
    }
    _refresh();
  }

  Widget _chip(_F f) {
    final candidate = _draft.fields[f];
    final key = ValueKey('intake-field-${f.name}');
    if (candidate == null) {
      return ActionChip(
        key: key,
        avatar: const Icon(Icons.add, size: 16),
        label: Text(_label(f)),
        onPressed: _disabled ? null : () => _edit(f),
      );
    }
    final suffix = switch (candidate.source) {
      PlanIntakeSource.context => ' · 上下文',
      PlanIntakeSource.suggested => ' · 待确认',
      _ => '',
    };
    return InputChip(
      key: key,
      label: Text('${_label(f)} ${_display(f, candidate.value)}$suffix'),
      onPressed: _disabled ? null : () => _edit(f),
      onDeleted: _disabled ? null : () => _dismiss(f),
      deleteButtonTooltipMessage: '取消识别：${_label(f)}',
    );
  }
}

String _label(_F f) => switch (f) {
  _F.title => '任务名称',
  _F.scheduleDate => '安排日期',
  _F.scheduleTime => '安排时刻',
  _F.deadlineDate => '截止日期',
  _F.deadlineTime => '截止时刻',
  _F.repeat => '重复',
  _F.repeatUntil => '重复结束日',
  _F.repeatCount => '重复次数',
  _F.reminderMinutes => '提前提醒（分钟）',
  _F.quadrant => '四象限',
};

String _two(int n) => n.toString().padLeft(2, '0');

String _display(_F f, Object value) {
  if (value is DateTime) {
    return [
      value.year.toString(),
      _two(value.month),
      _two(value.day),
    ].join('-');
  }
  if (value is int && (f == _F.scheduleTime || f == _F.deadlineTime)) {
    return [_two(value ~/ 60), _two(value % 60)].join(':');
  }
  if (value is PlanIntakeRepeat) return _repeatText(value);
  if (value is Quadrant) return value.label;
  return value.toString();
}

String _repeatText(PlanIntakeRepeat r) {
  final n = r.interval, day = r.day, month = r.month;
  return switch (r.kind) {
    PlanIntakeRepeatKind.daily => '每天',
    PlanIntakeRepeatKind.workdays => '工作日',
    PlanIntakeRepeatKind.weekly =>
      '${n == 1 ? '每周' : '每隔$n周'}${r.weekdays.map((w) => '一二三四五六日'[w - 1]).join('、')}',
    PlanIntakeRepeatKind.intervalDays => '每隔$n天',
    PlanIntakeRepeatKind.monthly => '每月$day日',
    PlanIntakeRepeatKind.monthlyLastDay => '每月最后一天',
    PlanIntakeRepeatKind.monthlyNthWeekday =>
      '每月${r.nth == -1 ? '最后一' : '第${r.nth}'}个星期${'一二三四五六日'[r.weekdays.single - 1]}',
    PlanIntakeRepeatKind.yearly => '每年$month月$day日',
    PlanIntakeRepeatKind.afterCompletion => '每次完成后$n天',
  };
}

class _InputDialog extends StatefulWidget {
  const _InputDialog({
    required this.field,
    required this.current,
    required this.now,
  });
  final _F field;
  final Object? current;
  final DateTime now;

  @override
  State<_InputDialog> createState() => _InputDialogState();
}

class _InputDialogState extends State<_InputDialog> {
  late final TextEditingController _text = TextEditingController(
    text: widget.current == null ? '' : _display(widget.field, widget.current!),
  );
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _accept() {
    if (_text.value.isComposingRangeValid &&
        !_text.value.composing.isCollapsed) {
      return;
    }
    final text = _text.text.trim();
    Object? value;
    if (widget.field == _F.title) {
      if (text.isNotEmpty) value = text;
    } else if (widget.field == _F.repeat) {
      final draft = const NaturalPlanParser().parse(text, now: widget.now);
      if (draft.unrecognizedText.isEmpty &&
          !draft.issues.any((i) => i.blocking)) {
        value = draft.value<PlanIntakeRepeat>(_F.repeat);
      }
    } else {
      final n = int.tryParse(text);
      final minimum = widget.field == _F.repeatCount ? 1 : 0;
      if (n != null && n >= minimum) value = n;
    }
    if (value != null) {
      Navigator.of(context).pop(value);
    } else {
      setState(
        () => _error = switch (widget.field) {
          _F.title => '请输入任务名称。',
          _F.repeat => '请填写一个支持的重复规则。',
          _F.repeatCount => '请输入大于零的整数。',
          _ => '请输入零或正整数。',
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final field = widget.field;
    return AlertDialog(
      title: Text(_label(field)),
      content: TextField(
        key: const ValueKey('intake-field-value'),
        controller: _text,
        autofocus: true,
        keyboardType: field == _F.repeatCount || field == _F.reminderMinutes
            ? TextInputType.number
            : TextInputType.text,
        decoration: InputDecoration(
          hintText: field == _F.repeat ? '例如：每周一三五、每隔三天、每月最后一天' : null,
          errorText: _error,
        ),
        onSubmitted: (_) => _accept(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _accept, child: const Text('确定')),
      ],
    );
  }
}
