import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/state/app_scope.dart';
import '../../../../app/theme/app_motion.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/models/quadrant.dart';
import '../../../../shared/models/recurrence_rule.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/motion.dart';
import '../../../../shared/widgets/tag_chips.dart';
import '../../../tasks/presentation/widgets/tag_manager_sheet.dart';

/// 计划编辑界面的提交结果。
///
/// V1.1.0 起除了「什么时候做什么」，还带回时间段、提醒与重复规则。
/// 这些字段都有默认值，老调用方（只传标题 / 时间 / 备注）不用改。
@immutable
class PlanEditorResult {
  const PlanEditorResult({
    required this.title,
    required this.at,
    required this.note,
    this.quadrant,
    this.allDay = false,
    this.endAt,
    this.remindBeforeMinutes = PlanEntry.remindOff,
    this.remindDue = false,
    this.repeatFreq,
    this.repeatStep = 1,
    this.repeatUntil,
    this.tagIds = const <String>[],
  });

  final String title;
  final DateTime at;
  final String note;

  /// 四象限归类。
  ///
  /// V1.1.1 起 null 是一个明确的「不加入四象限」，不再借用
  /// [Quadrant.importantNotUrgent] 当默认值：用户没选过，就不该被
  /// 系统自动塞进某个格子。
  final Quadrant? quadrant;

  /// 全天任务：不占时间轴，周视图放顶部
  final bool allDay;

  /// 结束时刻；为空表示只有一个时刻
  final DateTime? endAt;

  final int remindBeforeMinutes;
  final bool remindDue;

  /// 为空表示不重复
  final RecurrenceFreq? repeatFreq;

  /// 间隔：每 N 天 / 周 / 月
  final int repeatStep;

  /// 重复结束日期（含），为空表示一直重复
  final DateTime? repeatUntil;

  /// 计划标签（属于计划那一套，与计时项的标签互不相通）
  final List<String> tagIds;

  bool get isRepeating => repeatFreq != null;
}

/// 新增 / 编辑计划的弹窗。
///
/// 只处理「什么时候做什么」：标题、日期、时间、备注、提醒，
/// 不涉及计时方式——那是待办自己的事。
///
/// 重复规则只在**新建**时可选：编辑某一期时改规则会牵连整条系列，
/// 那种决定必须由用户在日历上明确选择「仅本次 / 整个系列」，
/// 页面会在打开本弹窗之前先问清楚，弹窗本身不提供第二处入口。
class PlanEditorSheet extends StatefulWidget {
  const PlanEditorSheet({
    super.key,
    required this.initialDay,
    required this.onSubmit,
    this.initialPlan,
    this.initialTitle,
    this.onDelete,
    this.allowRepeat = true,
  });

  /// 新建时的默认日期（编辑模式下由计划自身的 at 覆盖）
  final DateTime initialDay;

  /// 有值即编辑模式
  final PlanEntry? initialPlan;

  /// 新建时预填的「要做什么」（收集箱的笔记转过来时用），仍然可编辑
  final String? initialTitle;

  final void Function(PlanEditorResult result) onSubmit;

  /// 编辑模式下删除这条计划（由调用方弹确认框）
  final VoidCallback? onDelete;

  /// 是否提供「重复」这一行（编辑已有计划时关掉）
  final bool allowRepeat;

  @override
  State<PlanEditorSheet> createState() => _PlanEditorSheetState();
}

class _PlanEditorSheetState extends State<PlanEditorSheet> {
  late final TextEditingController _titleController = TextEditingController(
    text: widget.initialPlan?.title ?? widget.initialTitle ?? '',
  );
  late final TextEditingController _noteController = TextEditingController(
    text: widget.initialPlan?.note ?? '',
  );

  late DateTime _at = widget.initialPlan?.at ?? _defaultTime(widget.initialDay);
  late bool _allDay = widget.initialPlan?.allDay ?? false;
  late DateTime? _endAt = widget.initialPlan?.endAt;
  // 编辑已有计划时回显原归类；新建时默认「不加入四象限」
  late Quadrant? _quadrant = widget.initialPlan?.quadrant;
  late int _remindBefore =
      widget.initialPlan?.remindBeforeMinutes ?? PlanEntry.remindOff;
  late bool _remindDue = widget.initialPlan?.remindDue ?? false;

  RecurrenceFreq? _repeatFreq;
  int _repeatStep = 1;
  DateTime? _repeatUntil;

  late final Set<String> _tagIds = <String>{
    ...?widget.initialPlan?.tagIds,
  };

  bool _titleInvalid = false;

  bool get _isEditing => widget.initialPlan != null;

  /// 新建的默认时间：选中的那天就取下一个整点，其它日期取上午 9 点
  static DateTime _defaultTime(DateTime day) {
    final DateTime now = DateTime.now();
    if (DateUtils.isSameDay(day, now)) {
      return DateTime(
        day.year,
        day.month,
        day.day,
        (now.hour + 1).clamp(0, 23),
      );
    }
    return DateTime(day.year, day.month, day.day, 9);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: DateTime(_at.year - 2),
      lastDate: DateTime(_at.year + 3),
    );
    if (picked == null) {
      return;
    }
    setState(() {
      _at = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _at.hour,
        _at.minute,
      );
      // 结束时刻跟着日期走，否则跨天时会变成「结束早于开始」
      final DateTime? end = _endAt;
      if (end != null) {
        _endAt = DateTime(
          picked.year,
          picked.month,
          picked.day,
          end.hour,
          end.minute,
        );
      }
    });
  }

  Future<void> _pickTime() async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _at.hour, minute: _at.minute),
    );
    if (picked == null) {
      return;
    }
    setState(() {
      final Duration? span = _span;
      _at = DateTime(_at.year, _at.month, _at.day, picked.hour, picked.minute);
      // 改了开始时间就把时长平移过去，用户不用再改一次结束
      if (span != null) {
        _endAt = _at.add(span);
      }
    });
  }

  Duration? get _span {
    final DateTime? end = _endAt;
    if (end == null || !end.isAfter(_at)) {
      return null;
    }
    return end.difference(_at);
  }

  Future<void> _pickEnd() async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        _endAt ?? _at.add(const Duration(hours: 1)),
      ),
    );
    if (picked == null) {
      return;
    }
    DateTime end = DateTime(
      _at.year,
      _at.month,
      _at.day,
      picked.hour,
      picked.minute,
    );
    // 结束早于开始 → 当作跨到第二天（23:00 → 01:00 这种夜里的安排）
    if (!end.isAfter(_at)) {
      end = end.add(const Duration(days: 1));
    }
    setState(() => _endAt = end);
  }

  Future<T?> _pickOption<T>({
    required String title,
    required List<(T, String)> options,
    required T current,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      builder: (BuildContext sheetContext) {
        final AppPalette palette = AppPalette.of(sheetContext);
        final TextTheme textTheme = Theme.of(sheetContext).textTheme;
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Text(title, style: textTheme.titleMedium),
                ),
                for (final (T, String) option in options)
                  ListTile(
                    dense: true,
                    title: Text(option.$2),
                    trailing: option.$1 == current
                        ? Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: Theme.of(sheetContext).colorScheme.primary,
                          )
                        : null,
                    onTap: () => Navigator.of(sheetContext).pop(option.$1),
                  ),
                Divider(height: 1, thickness: 1, color: palette.border),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<int?> _askNumber({
    required String title,
    required String hint,
    int initial = 1,
    int min = 1,
    int max = 999,
  }) async {
    final TextEditingController controller = TextEditingController(
      text: '$initial',
    );
    final String? error = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        String? invalid;
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setLocal) {
            return AlertDialog(
              title: Text(title),
              content: TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(hintText: hint, errorText: invalid),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(CopyScope.of(dialogContext).cancel),
                ),
                TextButton(
                  onPressed: () {
                    final int? value = int.tryParse(controller.text.trim());
                    if (value == null || value < min || value > max) {
                      setLocal(() {
                        invalid = CopyScope.of(
                          dialogContext,
                        ).planSheetCustomInvalid;
                      });
                      return;
                    }
                    Navigator.of(dialogContext).pop('$value');
                  },
                  child: Text(CopyScope.of(dialogContext).confirm),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
    return error == null ? null : int.tryParse(error);
  }

  Future<void> _pickRepeat() async {
    final AppCopy copy = CopyScope.of(context);
    final String current = _repeatFreq == null
        ? 'none'
        : '${_repeatFreq!.name}:$_repeatStep';
    final String? picked = await _pickOption<String>(
      title: copy.planSheetRepeatLabel,
      current: current,
      options: <(String, String)>[
        ('none', copy.planSheetRepeatNone),
        ('${RecurrenceFreq.daily.name}:1', copy.planSheetRepeatDaily),
        ('${RecurrenceFreq.weekly.name}:1', copy.planSheetRepeatWeekly),
        ('${RecurrenceFreq.monthly.name}:1', copy.planSheetRepeatMonthly),
        ('custom', copy.planSheetCustomTitle),
      ],
    );
    if (picked == null || !mounted) {
      return;
    }
    if (picked == 'none') {
      setState(() {
        _repeatFreq = null;
        _repeatStep = 1;
        _repeatUntil = null;
      });
      return;
    }
    if (picked == 'custom') {
      await _askCustomRepeat();
      return;
    }
    final List<String> parts = picked.split(':');
    setState(() {
      _repeatFreq = _freqOf(parts.first);
      _repeatStep = 1;
    });
  }

  Future<void> _askCustomRepeat() async {
    final AppCopy copy = CopyScope.of(context);
    final RecurrenceFreq? base = await _pickOption<RecurrenceFreq>(
      title: copy.planSheetCustomTitle,
      current: _repeatFreq ?? RecurrenceFreq.daily,
      options: <(RecurrenceFreq, String)>[
        (RecurrenceFreq.daily, copy.repeatUnitDay),
        (RecurrenceFreq.weekly, copy.repeatUnitWeek),
        (RecurrenceFreq.monthly, copy.repeatUnitMonth),
      ],
    );
    if (base == null || !mounted) {
      return;
    }
    final int? step = await _askNumber(
      title: copy.planSheetCustomTitle,
      hint: copy.planSheetCustomHint,
      initial: _repeatStep,
      max: 365,
    );
    if (step == null || !mounted) {
      return;
    }
    setState(() {
      _repeatFreq = base;
      _repeatStep = step;
    });
  }

  Future<void> _pickRepeatUntil() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _repeatUntil ?? _at.add(const Duration(days: 30)),
      firstDate: _at,
      lastDate: DateTime(_at.year + 5),
    );
    if (picked == null) {
      return;
    }
    setState(() => _repeatUntil = DateUtils.dateOnly(picked));
  }

  Future<void> _pickRemind() async {
    final AppCopy copy = CopyScope.of(context);
    final String current = _remindBefore >= 0
        ? 'lead:$_remindBefore'
        : (_remindDue ? 'due' : 'off');
    final String? picked = await _pickOption<String>(
      title: copy.planSheetRemindLabel,
      current: current,
      options: <(String, String)>[
        ('off', copy.planSheetRemindNone),
        for (final int minutes in const <int>[5, 10, 15, 30, 60])
          ('lead:$minutes', copy.planSheetRemindLead(minutes)),
        if (_remindBefore >= 0 &&
            !const <int>[5, 10, 15, 30, 60].contains(_remindBefore))
          ('lead:$_remindBefore', copy.planSheetRemindLead(_remindBefore)),
        ('due', copy.planSheetRemindDue),
        ('custom', copy.planSheetCustomTitle),
      ],
    );
    if (picked == null || !mounted) {
      return;
    }
    if (picked == 'off') {
      setState(() {
        _remindBefore = PlanEntry.remindOff;
        _remindDue = false;
      });
      return;
    }
    if (picked == 'due') {
      setState(() {
        _remindBefore = PlanEntry.remindOff;
        _remindDue = true;
      });
      return;
    }
    if (picked == 'custom') {
      final int? minutes = await _askNumber(
        title: copy.planSheetCustomTitle,
        hint: copy.planSheetCustomHint,
        initial: _remindBefore >= 0 ? _remindBefore : 20,
        max: PlanEntry.maxRemindMinutes,
      );
      if (minutes == null || !mounted) {
        return;
      }
      setState(() => _remindBefore = minutes);
      return;
    }
    setState(() {
      _remindBefore =
          int.tryParse(picked.split(':').last) ?? PlanEntry.remindOff;
      _remindDue = false;
    });
  }

  static RecurrenceFreq _freqOf(String name) {
    for (final RecurrenceFreq freq in RecurrenceFreq.values) {
      if (freq.name == name) {
        return freq;
      }
    }
    return RecurrenceFreq.daily;
  }

  String _repeatSummary(AppCopy copy) {
    final RecurrenceFreq? freq = _repeatFreq;
    if (freq == null) {
      return copy.planSheetRepeatNone;
    }
    if (_repeatStep == 1) {
      return switch (freq) {
        RecurrenceFreq.daily => copy.planSheetRepeatDaily,
        RecurrenceFreq.weekly => copy.planSheetRepeatWeekly,
        RecurrenceFreq.monthly => copy.planSheetRepeatMonthly,
      };
    }
    final String unit = switch (freq) {
      RecurrenceFreq.daily => copy.repeatUnitDay,
      RecurrenceFreq.weekly => copy.repeatUnitWeek,
      RecurrenceFreq.monthly => copy.repeatUnitMonth,
    };
    return copy.planSheetRepeatEvery(_repeatStep, unit);
  }

  String _remindSummary(AppCopy copy) {
    final bool lead = _remindBefore >= 0;
    if (lead && _remindDue) {
      return copy.planSheetRemindBoth;
    }
    if (lead) {
      return copy.planSheetRemindLead(_remindBefore);
    }
    return _remindDue ? copy.planSheetRemindDue : copy.planSheetRemindNone;
  }

  /// 就地新建一个计划标签并勾上
  Future<void> _createTagInline() async {
    final String? id = await showCreateTagDialog(context);
    if (id == null || !mounted) {
      return;
    }
    setState(() => _tagIds.add(id));
  }

  void _submit() {    final String title = _titleController.text.trim();
    _titleInvalid = title.isEmpty;
    if (_titleInvalid) {
      setState(() {});
      return;
    }
    widget.onSubmit(
      PlanEditorResult(
        title: title,
        at: _allDay ? DateUtils.dateOnly(_at) : _at,
        note: _noteController.text.trim(),
        quadrant: _quadrant,
        allDay: _allDay,
        endAt: _allDay
            ? null
            : _span == null
            ? null
            : _endAt,
        remindBeforeMinutes: _remindBefore,
        remindDue: _remindDue,
        repeatFreq: _repeatFreq,
        repeatStep: _repeatStep,
        repeatUntil: _repeatFreq == null ? null : _repeatUntil,
        tagIds: _tagIds.toList(growable: false),
      ),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final AppCopy copy = CopyScope.of(context);
    final Duration? span = _span;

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
                  _isEditing ? copy.planEditTitle : copy.planSheetTitle,
                  style: textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _titleController,
                  autofocus: !_isEditing && (widget.initialTitle ?? '').isEmpty,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  onChanged: (String value) {
                    if (_titleInvalid && value.trim().isNotEmpty) {
                      setState(() => _titleInvalid = false);
                    }
                  },
                  decoration: InputDecoration(
                    hintText: copy.planSheetHint,
                    errorText: _titleInvalid ? copy.planTitleRequired : null,
                  ),
                ),
                const SizedBox(height: 14),
                AppCard(
                  padding: EdgeInsets.zero,
                  showShadow: false,
                  child: Column(
                    children: <Widget>[
                      _PickerRow(
                        icon: Icons.event_rounded,
                        label: copy.planSheetDateLabel,
                        value: DateLabels.monthDayWithWeekday(_at),
                        onTap: _pickDate,
                      ),
                      Divider(height: 1, thickness: 1, color: palette.border),
                      _SwitchRow(
                        icon: Icons.wb_sunny_outlined,
                        label: copy.planSheetAllDayLabel,
                        value: _allDay,
                        onChanged: (bool value) => setState(() {
                          _allDay = value;
                          if (value) {
                            _endAt = null;
                          }
                        }),
                      ),
                      if (!_allDay) ...<Widget>[
                        Divider(height: 1, thickness: 1, color: palette.border),
                        _PickerRow(
                          icon: Icons.schedule_rounded,
                          label: copy.planSheetTimeLabel,
                          value: DateLabels.time(_at),
                          onTap: _pickTime,
                        ),
                        Divider(height: 1, thickness: 1, color: palette.border),
                        _PickerRow(
                          icon: Icons.timelapse_rounded,
                          label: copy.planSheetEndLabel,
                          value: span == null
                              ? copy.planSheetNoEnd
                              : '${DateLabels.time(_endAt!)} · '
                                    '${DateLabels.duration(span.inMinutes)}',
                          onTap: _pickEnd,
                          onClear: span == null
                              ? null
                              : () => setState(() => _endAt = null),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                AppCard(
                  padding: EdgeInsets.zero,
                  showShadow: false,
                  child: Column(
                    children: <Widget>[
                      if (widget.allowRepeat) ...<Widget>[
                        _PickerRow(
                          icon: Icons.repeat_rounded,
                          label: copy.planSheetRepeatLabel,
                          value: _repeatSummary(copy),
                          onTap: _pickRepeat,
                        ),
                        if (_repeatFreq != null) ...<Widget>[
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: palette.border,
                          ),
                          _PickerRow(
                            icon: Icons.event_repeat_rounded,
                            label: copy.planSheetRepeatUntilLabel,
                            value: _repeatUntil == null
                                ? copy.planSheetNoEnd
                                : DateLabels.monthDay(_repeatUntil!),
                            onTap: _pickRepeatUntil,
                            onClear: _repeatUntil == null
                                ? null
                                : () => setState(() => _repeatUntil = null),
                          ),
                        ],
                        Divider(height: 1, thickness: 1, color: palette.border),
                      ],
                      _PickerRow(
                        icon: Icons.notifications_none_rounded,
                        label: copy.planSheetRemindLabel,
                        value: _remindSummary(copy),
                        onTap: _pickRemind,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                AppCard(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  showShadow: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(
                            Icons.sell_outlined,
                            size: 16,
                            color: palette.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            copy.plansTagLabel,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: palette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TagChips(
                        tags: AppScope.of(context).planTags,
                        selected: _tagIds.toList(growable: false),
                        onToggle: (String id) => setState(() {
                          if (!_tagIds.remove(id)) {
                            _tagIds.add(id);
                          }
                        }),
                        onCreate: _createTagInline,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _noteController,
                  maxLines: 2,
                  minLines: 1,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(hintText: copy.planSheetNoteHint),
                ),
                // 四象限归类（V1.1.1）：默认「不加入四象限」，不再默认塞进
                // 「重要但不紧急」。名称与配色都走既有象限模型与文案层，
                // 换文案风格或加象限都不用改这里。
                const SizedBox(height: 14),
                AppCard(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  showShadow: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(
                            Icons.grid_view_rounded,
                            size: 16,
                            color: palette.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            copy.planSheetQuadrantLabel,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: palette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          _QuadrantChoice(
                            icon: Icons.remove_circle_outline_rounded,
                            label: copy.planSheetQuadrantNone,
                            color: palette.textSecondary,
                            selected: _quadrant == null,
                            onTap: () => setState(() => _quadrant = null),
                          ),
                          for (final Quadrant quadrant in Quadrant.values)
                            _QuadrantChoice(
                              icon: quadrant.icon,
                              // 名称走文案层：摆烂风格下显示别名，简约风格下
                              // 显示真实分类名，两套都不硬编码
                              label: copy.quadrantName(quadrant),
                              color: palette.quadrantColor(
                                quadrant.paletteIndex,
                              ),
                              selected: _quadrant == quadrant,
                              onTap: () => setState(() => _quadrant = quadrant),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _submit,
                    child: Text(
                      _isEditing ? copy.planEditSubmit : copy.planSheetSubmit,
                    ),
                  ),
                ),
                if (_isEditing && widget.onDelete != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onDelete!.call();
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: palette.quadrantColor(0),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 15),
                      label: Text(copy.delete),
                    ),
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

/// 一行「图标 + 标签 + 当前值 + 箭头」
class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  /// 有值时的「清除」按钮（例如取消结束时间）
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 17, color: palette.textSecondary),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(fontSize: 13, color: palette.textSecondary),
            ),
            const Spacer(),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.textPrimary,
                ),
              ),
            ),
            if (onClear != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                tooltip: '',
                icon: Icon(
                  Icons.close_rounded,
                  size: 15,
                  color: palette.textTertiary,
                ),
                onPressed: onClear,
              )
            else ...<Widget>[
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: palette.textTertiary,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 一行开关（全天）
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 17, color: palette.textSecondary),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(fontSize: 13, color: palette.textSecondary),
            ),
            const Spacer(),
            Switch.adaptive(
              value: value,
              onChanged: onChanged,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ],
        ),
      ),
    );
  }
}

/// 四象限归类的单个选项：胶囊形，选中时底色与描边同时提亮。
///
/// V1.1.1 新增。点一下立即生效（不额外弹确认），按下到变色之间
/// 给 150ms 过渡，避免「点了没反应」的错觉。
class _QuadrantChoice extends StatelessWidget {
  const _QuadrantChoice({
    required this.icon,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    // 读屏要靠 selected 才报得出「已选中」；底色与描边对读屏用户不可见。
    // excludeSemantics 必须开：否则子节点里的 Text 会和 label 合并，
    // 读屏把「重要且紧急」连报两遍。
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: AppMotion.of(context, AppMotion.quick),
          curve: AppMotion.standard,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            // 选中 = 实底 + 深色描边；未选中 = 透明底 + 淡描边。
            // 只靠「底色深浅」区分是不够的：灰调选项与卡片底色太接近，
            // 真机上看不出到底选了哪个。
            color: selected ? color.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? color.withValues(alpha: 0.6)
                  : palette.border.withValues(alpha: 0.9),
              width: selected ? 1.3 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                icon,
                size: 13,
                color: selected ? color : palette.textTertiary,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.2,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? color : palette.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
