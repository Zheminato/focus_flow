import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/utils/date_labels.dart';
import 'plan_quick_actions.dart';
import 'plan_summary_labels.dart';

/// Today's checklist is intentionally separate from the time-grid calendar.
class DesktopPlannerToday extends StatelessWidget {
  const DesktopPlannerToday({
    super.key,
    required this.today,
    required this.overdue,
    required this.todayPlans,
    required this.onEdit,
    required this.onCreate,
    required this.onStatus,
    required this.onReschedule,
    this.onEditSeries,
  });

  final DateTime today;
  final List<PlanEntry> overdue;
  final List<PlanEntry> todayPlans;
  final ValueChanged<PlanEntry> onEdit;
  final VoidCallback onCreate;
  final void Function(PlanEntry, PlanStatus) onStatus;
  final void Function(PlanEntry, DateTime) onReschedule;
  final ValueChanged<PlanEntry>? onEditSeries;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final theme = Theme.of(context);
    final overdueIds = overdue.map((p) => p.id).toSet();
    final pending = todayPlans
        .where(
          (p) => p.status == PlanStatus.pending && !overdueIds.contains(p.id),
        )
        .toList(growable: false);
    final older = pending
        .where((p) {
          final due = p.effectiveDeadline;
          return p.day.isBefore(today) &&
              (due == null || DateUtils.dateOnly(due.toLocal()) != today);
        })
        .toList(growable: false);
    final olderIds = older.map((entry) => entry.id).toSet();
    final current = pending.where((p) => !olderIds.contains(p.id)).toList();
    final handled = todayPlans
        .where((p) => p.status != PlanStatus.pending)
        .toList(growable: false);

    Widget groupHeader(String label, int count, Color color) => Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.titleSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            count.toString(),
            style: theme.textTheme.labelMedium?.copyWith(
              color: palette.textSecondary,
            ),
          ),
        ],
      ),
    );

    Widget row(PlanEntry plan, {bool late = false, bool showDate = false}) {
      final due = plan.deadline?.toLocal();
      final at = plan.at.toLocal();
      final reminder = [
        if (late || showDate) DateLabels.monthDay(at),
        DateLabels.time(at),
        if (due != null)
          '截止 ' +
              DateLabels.monthDay(due) +
              (plan.deadlineHasTime ? ' ' + DateLabels.time(due) : ''),
        if (plan.isOccurrence) planRecurrenceHint(context, plan),
        if (plan.status == PlanStatus.abandoned) '已放弃',
      ].join(' · ');
      return Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Material(
          key: ValueKey('today-plan-' + plan.id),
          color: palette.cardSubtle,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: palette.border),
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => onEdit(plan),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 3, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          plan.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: plan.status == PlanStatus.pending
                                ? palette.textPrimary
                                : palette.textSecondary,
                            decoration: plan.isDone
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          reminder,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: late
                                ? theme.colorScheme.error
                                : palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              PlanQuickActions(
                plan: plan,
                today: today,
                onStatus: (s) => onStatus(plan, s),
                onReschedule: (d) => onReschedule(plan, d),
                onEdit: () => onEdit(plan),
                onEditSeries: plan.isOccurrence && onEditSeries != null
                    ? () => onEditSeries!(plan)
                    : null,
              ),
              const SizedBox(width: 3),
            ],
          ),
        ),
      );
    }

    final content = <Widget>[
      if (overdue.isNotEmpty) ...[
        groupHeader('逾期未处理', overdue.length, theme.colorScheme.error),
        for (final p in overdue) row(p, late: true),
        const SizedBox(height: 16),
      ],
      groupHeader('今天待办', current.length, palette.textPrimary),
      if (current.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 3),
          child: Row(
            children: [
              Expanded(
                child: Text('今天没有待处理的计划', style: theme.textTheme.bodySmall),
              ),
              TextButton.icon(
                onPressed: onCreate,
                icon: const Icon(Icons.add, size: 17),
                label: const Text('添加'),
              ),
            ],
          ),
        )
      else
        for (final p in current) row(p),
      if (older.isNotEmpty)
        Material(
          color: Colors.transparent,
          child: ExpansionTile(
            key: const PageStorageKey('planner-today-older-pending'),
            tilePadding: const EdgeInsets.symmetric(horizontal: 4),
            title: Text(
              '往期未完成 ${older.length}',
              style: theme.textTheme.titleSmall,
            ),
            children: [for (final p in older) row(p, showDate: true)],
          ),
        ),
      if (handled.isNotEmpty) ...[
        const SizedBox(height: 10),
        Material(
          color: Colors.transparent,
          child: ExpansionTile(
            key: const PageStorageKey('planner-today-handled'),
            tilePadding: const EdgeInsets.symmetric(horizontal: 4),
            title: Text(
              '今天已处理 ' + handled.length.toString(),
              style: theme.textTheme.titleSmall,
            ),
            children: [for (final p in handled) row(p)],
          ),
        ),
      ],
    ];
    return LayoutBuilder(
      builder: (context, limits) => ListView.builder(
        key: const PageStorageKey('planner-today-scroll'),
        padding: EdgeInsets.symmetric(
          horizontal: limits.maxWidth >= 740 ? 24 : 10,
          vertical: 15,
        ),
        itemCount: content.length,
        itemBuilder: (context, i) => Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: content[i],
          ),
        ),
      ),
    );
  }
}
