import 'package:material_ui/material_ui.dart';

import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/utils/date_labels.dart';

/// Warn about the change in the scheduled day, never silently move the deadline.
Future<bool> confirmPlanDatePastDeadline(
  BuildContext context,
  PlanEntry plan,
  DateTime target,
) async {
  final due = plan.deadline;
  if (due == null ||
      !DateUtils.dateOnly(target.toLocal())
          .isAfter(DateUtils.dateOnly(due.toLocal()))) {
    return true;
  }
  return await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('安排会超过截止日期'),
          content: Text(
            '日历安排将移到 ${DateLabels.monthDayWithWeekday(target.toLocal())}，'
            '原截止日期 ${DateLabels.monthDayWithWeekday(due.toLocal())} 不变。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('继续改期'),
            ),
          ],
        ),
      ) ??
      false;
}
