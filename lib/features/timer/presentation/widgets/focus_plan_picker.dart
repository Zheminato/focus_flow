import 'package:material_ui/material_ui.dart';

import '../../../../app/state/app_state.dart';
import '../../../../shared/models/plan_entry.dart';

/// Selects one concrete, actionable occurrence without changing its status.
Future<PlanEntry?> showFocusPlanPicker(BuildContext context, AppState state) {
  var day = DateUtils.dateOnly(state.today);
  String number(int value) => value.toString().padLeft(2, '0');
  String dateLabel(DateTime value) =>
      [value.year, value.month, value.day].join(' / ');
  return showDialog<PlanEntry>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, refresh) {
        final plans = state
            .plansOn(day)
            .where(
              (plan) => plan.status == PlanStatus.pending && !plan.suppressed,
            )
            .toList(growable: false);
        void shift(int delta) => refresh(() {
          day = DateTime(day.year, day.month, day.day + delta);
        });
        return AlertDialog(
          title: const Text('关联计划'),
          content: SizedBox(
            width: 390,
            height: 320,
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: '前一天',
                      onPressed: () => shift(-1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: TextButton.icon(
                        onPressed: () async {
                          final chosen = await showDatePicker(
                            context: context,
                            initialDate: day,
                            firstDate: DateTime(day.year - 100),
                            lastDate: DateTime(day.year + 100, 12, 31),
                          );
                          if (chosen != null && context.mounted) {
                            refresh(() => day = chosen);
                          }
                        },
                        icon: const Icon(
                          Icons.calendar_today_outlined,
                          size: 16,
                        ),
                        label: Text(dateLabel(day)),
                      ),
                    ),
                    IconButton(
                      tooltip: '后一天',
                      onPressed: () => shift(1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                Expanded(
                  child: plans.isEmpty
                      ? const Center(child: Text('这一天没有未完成计划'))
                      : ListView.builder(
                          itemCount: plans.length,
                          itemBuilder: (context, i) {
                            final plan = plans[i];
                            return ListTile(
                              key: ValueKey('timer-link-' + plan.id),
                              title: Text(
                                plan.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                number(plan.at.hour) +
                                    ':' +
                                    number(plan.at.minute),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.pop(dialog, plan),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
          ],
        );
      },
    ),
  );
}
