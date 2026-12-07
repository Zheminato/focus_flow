import 'package:material_ui/material_ui.dart';

import '../../../../shared/models/plan_reminder.dart';

String _lead(int minutes) => switch (minutes) {
  0 => '准时',
  1440 => '提前 1 天',
  _ => '提前 $minutes 分钟',
};

String planReminderLabel(PlanReminder rule) {
  final at = rule.at?.toLocal();
  if (at == null) {
    final prefix = rule.basis == PlanReminderBasis.deadline ? '按截止' : '按安排';
    return '$prefix · ${_lead(rule.minutes!)}';
  }
  final hour = at.hour.toString().padLeft(2, '0');
  final minute = at.minute.toString().padLeft(2, '0');
  return '固定 · ${at.year}/${at.month}/${at.day} $hour:$minute';
}

class PlanReminderDialog extends StatefulWidget {
  const PlanReminderDialog({
    super.key,
    required this.now,
    required this.hasDeadline,
    this.initial,
    this.scheduledAt,
    this.deadlineAt,
  });

  final DateTime now;
  final bool hasDeadline;
  final PlanReminder? initial;
  final DateTime? scheduledAt;
  final DateTime? deadlineAt;

  @override
  State<PlanReminderDialog> createState() => _PlanReminderDialogState();
}

class _PlanReminderDialogState extends State<PlanReminderDialog> {
  static const _presets = [0, 5, 15, 30, 60, 1440];
  late PlanReminderBasis _basis =
      widget.initial?.basis ?? PlanReminderBasis.scheduled;
  late DateTime _at =
      widget.initial?.at?.toLocal() ??
      widget.now.toLocal().add(const Duration(hours: 1));
  late bool _custom = !_presets.contains(widget.initial?.minutes ?? 15);
  late final _leadController = TextEditingController(
    text: '${widget.initial?.minutes ?? 15}',
  );

  @override
  void dispose() {
    _leadController.dispose();
    super.dispose();
  }

  Future<void> _date() async {
    final next = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
      helpText: '选择提醒日期',
    );
    if (!mounted || next == null) return;
    setState(() {
      _at = DateTime(next.year, next.month, next.day, _at.hour, _at.minute);
    });
  }

  Future<void> _time() async {
    final next = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
      helpText: '选择提醒时刻',
    );
    if (!mounted || next == null) return;
    setState(() {
      _at = DateTime(_at.year, _at.month, _at.day, next.hour, next.minute);
    });
  }

  @override
  Widget build(BuildContext context) {
    final minutes = int.tryParse(_leadController.text.trim()) ?? -1;
    final absolute = _basis == PlanReminderBasis.absolute;
    final alreadyPast = absolute && !_at.isAfter(widget.now);
    final base = switch (_basis) {
      PlanReminderBasis.scheduled => widget.scheduledAt,
      PlanReminderBasis.deadline => widget.deadlineAt,
      PlanReminderBasis.absolute => null,
    };
    final firstDue = base?.subtract(Duration(minutes: minutes));
    final relativeAlreadyPast =
        minutes >= 0 && firstDue != null && !firstDue.isAfter(widget.now);
    final result = switch (_basis) {
      PlanReminderBasis.scheduled => PlanReminder.scheduled(minutes),
      PlanReminderBasis.deadline => PlanReminder.deadline(minutes),
      PlanReminderBasis.absolute => PlanReminder.absolute(_at),
    };
    return AlertDialog(
      title: Text(widget.initial == null ? '添加提醒' : '编辑提醒'),
      scrollable: true,
      content: SizedBox(
        width: 332,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final (basis, label) in const [
                  (PlanReminderBasis.scheduled, '按安排'),
                  (PlanReminderBasis.deadline, '按截止'),
                  (PlanReminderBasis.absolute, '固定时间'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _basis == basis,
                    onSelected:
                        basis == PlanReminderBasis.deadline &&
                            !widget.hasDeadline
                        ? null
                        : (_) => setState(() => _basis = basis),
                  ),
              ],
            ),
            if (!widget.hasDeadline) const Text('设置截止日期后，可添加截止提醒。'),
            const SizedBox(height: 12),
            if (absolute)
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _date,
                    child: Text('${_at.year}/${_at.month}/${_at.day}'),
                  ),
                  OutlinedButton(
                    onPressed: _time,
                    child: Text(TimeOfDay.fromDateTime(_at).format(context)),
                  ),
                  if (alreadyPast)
                    Text(
                      '该时刻已过去，请选择未来时间。',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              )
            else ...[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final value in _presets)
                    ChoiceChip(
                      selected: !_custom && minutes == value,
                      label: Text(_lead(value)),
                      onSelected: (_) => setState(() {
                        _custom = false;
                        _leadController.text = '$value';
                      }),
                    ),
                  ChoiceChip(
                    selected: _custom,
                    label: const Text('自定义'),
                    onSelected: (_) => setState(() => _custom = true),
                  ),
                ],
              ),
              if (relativeAlreadyPast)
                Text(
                  '本次提醒时间已过。重复计划的后续实例仍按规则提醒。',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (_custom)
                TextField(
                  controller: _leadController,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: '提前分钟数',
                    errorText: result.isValid ? null : '请输入 0–525600 的整数',
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed:
              !result.isValid ||
                  alreadyPast ||
                  (_basis == PlanReminderBasis.deadline && !widget.hasDeadline)
              ? null
              : () => Navigator.pop(context, result),
          child: const Text('确认'),
        ),
      ],
    );
  }
}
