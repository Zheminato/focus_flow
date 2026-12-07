import 'package:material_ui/material_ui.dart';

import '../../../../shared/utils/date_labels.dart';
import '../../r2/recurrence/recurrence_engine.dart';

String seriesFrequencyText(RecurrenceFrequency value) => switch (value) {
  RecurrenceFrequency.daily => '每日',
  RecurrenceFrequency.workdays => '工作日',
  RecurrenceFrequency.weekly => '每周',
  RecurrenceFrequency.monthly => '每月',
  RecurrenceFrequency.yearly => '每年',
  RecurrenceFrequency.afterCompletion => '按完成日期',
};

typedef SeriesRuleChoice = ({RecurrenceRule rule, DateTime at});

Future<SeriesRuleChoice?> showSeriesRuleEditor(
  BuildContext context, {
  required RecurrenceRule initial,
  required DateTime at,
}) => showDialog<SeriesRuleChoice>(
  context: context,
  builder: (_) => _SeriesRules(initial: initial, at: at),
);

enum _End { unlimited, count, until }

class _SeriesRules extends StatefulWidget {
  const _SeriesRules({required this.initial, required this.at});
  final RecurrenceRule initial;
  final DateTime at;

  @override
  State<_SeriesRules> createState() => _SeriesRulesState();
}

class _SeriesRulesState extends State<_SeriesRules> {
  late DateTime _at = widget.at;
  late RecurrenceFrequency _frequency = widget.initial.frequency;
  late Set<int> _weekdays = widget.initial.weekdays.isEmpty
      ? {_at.weekday}
      : {...widget.initial.weekdays};
  late MonthlyPattern _monthly = widget.initial.monthlyPattern;
  late int? _interval = widget.initial.interval;
  late int? _day = widget.initial.dayOfMonth ?? _at.day;
  late int? _month = widget.initial.monthOfYear ?? _at.month;
  late int _weekday = widget.initial.weekday ?? _at.weekday;
  late int _nth = widget.initial.nth ?? 1;
  late int? _count = widget.initial.count ?? 3;
  late DateTime? _until = widget.initial.until;
  late _End _end = _until != null
      ? _End.until
      : widget.initial.count != null
      ? _End.count
      : _End.unlimited;
  static const _days = ['一', '二', '三', '四', '五', '六', '日'];

  RecurrenceRule? get _rule {
    final fixedDay =
        _frequency == RecurrenceFrequency.yearly ||
        _frequency == RecurrenceFrequency.monthly &&
            _monthly == MonthlyPattern.day;
    if (_interval == null ||
        _end == _End.count && _count == null ||
        _end == _End.until && _until == null ||
        fixedDay && _day == null ||
        _frequency == RecurrenceFrequency.yearly && _month == null ||
        _frequency == RecurrenceFrequency.weekly && _weekdays.isEmpty)
      return null;
    return RecurrenceRule(
      frequency: _frequency,
      interval: _interval!,
      weekdays: _frequency == RecurrenceFrequency.weekly ? _weekdays : {},
      monthlyPattern: _frequency == RecurrenceFrequency.monthly
          ? _monthly
          : MonthlyPattern.day,
      dayOfMonth: fixedDay ? _day : null,
      monthOfYear: _frequency == RecurrenceFrequency.yearly ? _month : null,
      nth:
          _frequency == RecurrenceFrequency.monthly &&
              _monthly == MonthlyPattern.nthWeekday
          ? _nth
          : null,
      weekday:
          _frequency == RecurrenceFrequency.monthly &&
              _monthly == MonthlyPattern.nthWeekday
          ? _weekday
          : null,
      count: _end == _End.count ? _count : null,
      until: _end == _End.until ? _until : null,
    );
  }

  Widget _number(String label, int? initial, ValueChanged<int?> onChanged) =>
      TextFormField(
        key: ValueKey(label),
        initialValue: initial?.toString(),
        decoration: InputDecoration(labelText: label),
        keyboardType: TextInputType.number,
        onChanged: (value) =>
            setState(() => onChanged(int.tryParse(value.trim()))),
      );

  Widget _choice<T>(
    String label,
    T value,
    Iterable<T> options,
    String Function(T) text,
    ValueChanged<T> update,
  ) => DropdownButtonFormField<T>(
    key: ValueKey(label),
    initialValue: value,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final option in options)
        DropdownMenuItem(value: option, child: Text(text(option))),
    ],
    onChanged: (selected) {
      if (selected != null) setState(() => update(selected));
    },
  );

  @override
  Widget build(BuildContext context) {
    final rule = _rule;
    final issue = rule == null
        ? RecurrenceIssue.invalidField
        : RecurrenceEngine.validate(rule, _at);
    final starts = issue == RecurrenceIssue.firstDateMismatch && rule != null
        ? RecurrenceEngine.candidateStarts(rule, _at)
        : const <DateTime>[];
    final preview =
        issue == null &&
            rule != null &&
            rule.frequency != RecurrenceFrequency.afterCompletion
        ? RecurrenceEngine.preview(rule, _at)
        : const <RecurrenceOccurrence>[];
    final relative =
        widget.initial.frequency == RecurrenceFrequency.afterCompletion;
    return AlertDialog(
      title: const Text('编辑重复规则'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              _choice(
                '频率',
                _frequency,
                [
                  for (final value in RecurrenceFrequency.values)
                    if ((value == RecurrenceFrequency.afterCompletion) ==
                        relative)
                      value,
                ],
                seriesFrequencyText,
                (value) => _frequency = value,
              ),
              _number('间隔', _interval, (value) => _interval = value),
              if (_frequency == RecurrenceFrequency.weekly)
                Wrap(
                  spacing: 6,
                  children: [
                    for (var i = 1; i <= 7; i++)
                      FilterChip(
                        label: Text('周${_days[i - 1]}'),
                        selected: _weekdays.contains(i),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            _weekdays.add(i);
                          } else {
                            _weekdays.remove(i);
                          }
                        }),
                      ),
                  ],
                ),
              if (_frequency == RecurrenceFrequency.monthly)
                _choice(
                  '月重复方式',
                  _monthly,
                  MonthlyPattern.values,
                  (pattern) => switch (pattern) {
                    MonthlyPattern.day => '指定日期',
                    MonthlyPattern.lastDay => '最后一天',
                    MonthlyPattern.nthWeekday => '第几个星期几',
                  },
                  (value) => _monthly = value,
                ),
              if (_frequency == RecurrenceFrequency.yearly)
                _number('月份（1–12）', _month, (value) => _month = value),
              if (_frequency == RecurrenceFrequency.yearly ||
                  _frequency == RecurrenceFrequency.monthly &&
                      _monthly == MonthlyPattern.day)
                _number('日期（1–31）', _day, (value) => _day = value),
              if (_frequency == RecurrenceFrequency.monthly &&
                  _monthly == MonthlyPattern.nthWeekday) ...[
                _choice(
                  '第几周',
                  _nth,
                  [1, 2, 3, 4, 5, -1],
                  (value) => value == -1 ? '最后一周' : '第 $value 周',
                  (value) => _nth = value,
                ),
                _choice(
                  '星期',
                  _weekday,
                  [1, 2, 3, 4, 5, 6, 7],
                  (value) => '周${_days[value - 1]}',
                  (value) => _weekday = value,
                ),
              ],
              _choice(
                '结束条件',
                _end,
                _End.values,
                (value) => switch (value) {
                  _End.unlimited => '不结束',
                  _End.count => '指定次数',
                  _End.until => '指定结束日',
                },
                (value) => _end = value,
              ),
              if (_end == _End.count)
                _number('有效次数（含本次）', _count, (value) => _count = value),
              if (_end == _End.until)
                OutlinedButton(
                  onPressed: () async {
                    final first = DateUtils.dateOnly(_at);
                    final proposed = _until;
                    final result = await showDatePicker(
                      context: context,
                      initialDate: proposed != null && !proposed.isBefore(first)
                          ? proposed
                          : first,
                      firstDate: first,
                      lastDate: DateTime(9999, 12, 31),
                    );
                    if (result != null && mounted)
                      setState(() => _until = result);
                  },
                  child: Text(
                    _until == null ? '选择结束日期' : DateLabels.monthDay(_until!),
                  ),
                ),
              if (issue == RecurrenceIssue.firstDateMismatch)
                const Text('首次安排日期与重复规则不符，请明确选择合法起始日。'),
              if (starts.isNotEmpty)
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('可选起始日'),
                    for (final day in starts)
                      ActionChip(
                        label: Text('${day.year}年${DateLabels.monthDay(day)}'),
                        onPressed: () => setState(() => _at = day),
                      ),
                  ],
                ),
              if (issue == RecurrenceIssue.invalidField ||
                  issue == RecurrenceIssue.invalidEnd ||
                  (issue == RecurrenceIssue.firstDateMismatch &&
                      starts.isEmpty))
                const Text('输入不完整，或在结束日之前无合法安排。'),
              if (preview.isNotEmpty)
                Text(
                  '预览：${preview.map((e) => '${e.scheduledAt.year}年${DateLabels.monthDay(e.scheduledAt)}').join('、')}',
                ),
              if (relative) const Text('下次日期依本次实际完成日计算；不会预先生成。'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: issue == null && rule != null
              ? () => Navigator.of(context).pop((rule: rule, at: _at))
              : null,
          child: const Text('应用规则'),
        ),
      ],
    );
  }
}
