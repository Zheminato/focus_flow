import 'package:material_ui/material_ui.dart';

import '../../../../app/state/app_scope.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../r2/recurrence/recurrence_engine.dart';

String planRecurrenceHint(BuildContext context, PlanEntry plan) {
  if (plan.schedule != PlanSchedule.daily) return '';
  final app = context.dependOnInheritedWidgetOfExactType<AppScope>()?.notifier;
  final template = plan.isOccurrence ? app?.planRuleTemplate(plan) : plan;
  final encoded = template?.recurrenceSpec;
  if (encoded == null) {
    return template == null ? '重复计划' : '每天重复';
  }
  try {
    final rule = RecurrenceRule.decode(encoded);
    final count = rule.interval;
    final unit = switch (rule.frequency) {
      RecurrenceFrequency.daily => '天',
      RecurrenceFrequency.weekly => '周',
      RecurrenceFrequency.monthly => '月',
      RecurrenceFrequency.yearly => '年',
      _ => '',
    };
    if (rule.frequency == RecurrenceFrequency.workdays) return '工作日重复';
    if (rule.frequency == RecurrenceFrequency.afterCompletion) {
      return '完成后 $count 天重复';
    }
    return count == 1 ? '每$unit重复' : '每 $count $unit重复';
  } on FormatException {
    return '重复计划';
  } on ArgumentError {
    return '重复计划';
  } on TypeError {
    return '重复计划';
  }
}

String planScheduleHint(BuildContext context, PlanEntry plan) {
  final recurrence = planRecurrenceHint(context, plan);
  return [
    if (recurrence.isNotEmpty) recurrence,
    if (plan.deadline case final deadline?)
      '截止 ${DateLabels.monthDay(deadline.toLocal())}'
          '${plan.deadlineHasTime ? ' ${DateLabels.time(deadline.toLocal())}' : ''}',
  ].join(' · ');
}

String planStatusHint(PlanEntry plan) => switch (plan.status) {
  PlanStatus.pending => '',
  PlanStatus.completed => '已完成',
  PlanStatus.abandoned => '已放弃',
};
