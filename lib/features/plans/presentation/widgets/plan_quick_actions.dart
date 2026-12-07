import 'package:material_ui/material_ui.dart';

import '../../../../app/state/app_state.dart';

import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/utils/date_labels.dart';

enum PlanRescheduleChoice { cancel, move, keepBoth, skipOccurrence }

Future<PlanRescheduleChoice> showPlannerRescheduleChoice(
  BuildContext context, {
  required PlanEntry plan,
  required DateTime target,
  required List<PlanEntry> conflicts,
  bool keepOriginalTime = true,
}) async {
  final day = DateUtils.dateOnly(target.toLocal());
  final original = plan.at.toLocal();
  final scheduled = keepOriginalTime
      ? DateTime(day.year, day.month, day.day, original.hour, original.minute)
      : target.toLocal();
  final due = plan.deadline?.toLocal();
  final passesDeadline =
      due != null &&
      (plan.deadlineHasTime
          ? scheduled.isAfter(due)
          : day.isAfter(DateUtils.dateOnly(due)));
  if (conflicts.isEmpty && !passesDeadline) return PlanRescheduleChoice.move;
  return await showDialog<PlanRescheduleChoice>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(conflicts.isEmpty ? '安排会超过截止时间' : '所选日期已有同系列任务'),
          content: Text(
            [
              if (conflicts.isNotEmpty)
                '${DateLabels.monthDayWithWeekday(day)} 已有 ${conflicts.length} 次同系列任务。保留两次时，两个任务的状态仍分别记录。',
              if (passesDeadline)
                '原截止为 ${DateLabels.monthDayWithWeekday(due)}${plan.deadlineHasTime ? ' ${DateLabels.time(due)}' : ''}，调整安排不会更改截止。',
            ].join('\n\n'),
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, PlanRescheduleChoice.cancel),
              child: const Text('取消'),
            ),
            if (conflicts.isNotEmpty && plan.isOccurrence)
              TextButton(
                onPressed: () => Navigator.pop(
                  dialogContext,
                  PlanRescheduleChoice.skipOccurrence,
                ),
                child: const Text('跳过本次'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(
                dialogContext,
                conflicts.isEmpty
                    ? PlanRescheduleChoice.move
                    : PlanRescheduleChoice.keepBoth,
              ),
              child: Text(conflicts.isEmpty ? '仍然调整' : '保留两次'),
            ),
          ],
        ),
      ) ??
      PlanRescheduleChoice.cancel;
}

Future<bool> movePlannerOccurrenceWithUndo(
  BuildContext context,
  AppState state, {
  required PlanEntry plan,
  required DateTime target,
  required bool allowConflict,
  void Function(DateTime)? onMoved,
}) async {
  if (target.toLocal() == plan.at.toLocal()) return true;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final undo = await state.movePlanWithUndo(
    plan, target, allowConflict: allowConflict,
  );
  if (!context.mounted) return undo != null;
  if (undo == null) {
    messenger?.showSnackBar(const SnackBar(content: Text('任务或目标日期已变化，请重试')));
    return false;
  }
  onMoved?.call(target);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(SnackBar(
    content: Text(
      '${plan.isOccurrence ? '仅本次改期' : '已改期'}至 ${DateLabels.monthDay(target)} ${DateLabels.time(target)}',
    ),
    action: SnackBarAction(label: '撤销', onPressed: () async {
      if (await undo()) {
        if (context.mounted) onMoved?.call(plan.at);
      } else if (context.mounted) {
        messenger?.showSnackBar(const SnackBar(content: Text('计划已有新变化，无法自动撤销')));
      }
    }),
  ));
  return true;
}
enum _Action { tomorrow, date, abandon, edit, series }

class PlanQuickActions extends StatelessWidget {
  const PlanQuickActions({
    super.key,
    required this.plan,
    required this.today,
    required this.onStatus,
    required this.onReschedule,
    this.onEdit,
    this.onEditSeries,
  });

  final PlanEntry plan;
  final DateTime today;
  final ValueChanged<PlanStatus> onStatus;
  final ValueChanged<DateTime> onReschedule;
  final VoidCallback? onEdit;
  final VoidCallback? onEditSeries;

  Future<void> _handle(BuildContext context, _Action action) async {
    switch (action) {
      case _Action.tomorrow:
        final date = today.toLocal();
        onReschedule(DateTime(date.year, date.month, date.day + 1));
      case _Action.date:
        final initial = plan.at.toLocal();
        final picked = await showDatePicker(
          context: context,
          initialDate: initial,
          firstDate: DateTime(initial.year - 10),
          lastDate: DateTime(initial.year + 10, 12, 31),
        );
        if (picked != null && context.mounted) onReschedule(picked);
      case _Action.abandon:
        onStatus(PlanStatus.abandoned);
      case _Action.edit:
        onEdit?.call();
      case _Action.series:
        onEditSeries?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final complete = plan.status == PlanStatus.completed;
    final pending = plan.status == PlanStatus.pending;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: pending ? '完成任务' : '恢复未完成',
          child: Checkbox(
            visualDensity: VisualDensity.compact,
            value: plan.status == PlanStatus.abandoned ? null : complete,
            tristate: true,
            onChanged: (_) =>
                onStatus(pending ? PlanStatus.completed : PlanStatus.pending),
          ),
        ),
        PopupMenuButton<_Action>(
          tooltip: '任务操作',
          padding: EdgeInsets.zero,
          iconSize: 18,
          icon: const Icon(Icons.more_horiz_rounded),
          onSelected: (action) => _handle(context, action),
          itemBuilder: (context) => [
            if (pending) ...[
              const PopupMenuItem(value: _Action.tomorrow, child: Text('改到明天')),
              const PopupMenuItem(value: _Action.date, child: Text('选择日期…')),
              PopupMenuItem(
                value: _Action.abandon,
                child: Text(plan.isOccurrence ? '跳过本次' : '放弃'),
              ),
            ],
            if (onEdit != null)
              PopupMenuItem(
                value: _Action.edit,
                child: Text(plan.isOccurrence ? '编辑本次' : '编辑任务'),
              ),
            if (onEditSeries != null)
              const PopupMenuItem(value: _Action.series, child: Text('编辑重复规则')),
          ],
          enabled: pending || onEdit != null || onEditSeries != null,
        ),
      ],
    );
  }
}

/// All planner entry points commit and undo the same occurrence exception.
Future<bool> skipPlannerOccurrenceWithUndo(
  BuildContext context,
  AppState state,
  String occurrenceId,
) async {
  try {
    final skipped = await state.skipPlanOccurrence(occurrenceId);
    if (!context.mounted) return skipped;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(SnackBar(
      content: Text(skipped ? '已跳过本次' : '未跳过，请重新检查任务状态。'),
      action: skipped ? SnackBarAction(
        label: '撤销',
        onPressed: () async {
          bool restored;
          try {
            restored = await state.restoreSkippedPlanOccurrence(occurrenceId);
          } catch (_) {
            restored = false;
          }
          if (context.mounted) {
            messenger.showSnackBar(SnackBar(
              content: Text(restored
                  ? '已恢复本次'
                  : '未能撤销；已有记录或安排发生变化，原数据已保留。'),
            ));
          }
        },
      ) : null,
    ));
    return skipped;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('写入失败，原任务未修改。')),
      );
    }
    return false;
  }
}
