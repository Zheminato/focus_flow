import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/utils/date_labels.dart';
import 'plan_summary_labels.dart';

class DesktopAgendaBoard extends StatelessWidget {
  const DesktopAgendaBoard({
    super.key,
    required this.plans,
    required this.today,
    required this.onPlan,
    required this.onCreate,
    this.emptyText = '未来 30 天还没有计划',
    this.selectedDay,
  });

  final List<PlanEntry> plans;
  final DateTime today;
  final ValueChanged<PlanEntry> onPlan;
  final VoidCallback onCreate;
  final String emptyText;
  final DateTime? selectedDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final selected = selectedDay;
    final sorted = [
      for (final plan in plans)
        if (selected == null ||
            DateUtils.isSameDay(selected, plan.at.toLocal()))
          plan,
    ]..sort((a, b) => a.at.compareTo(b.at));
    final counts = <DateTime, int>{};
    final rows = <Object>[];
    for (final plan in sorted) {
      final day = DateUtils.dateOnly(plan.at.toLocal());
      if (selected == null && !counts.containsKey(day)) rows.add(day);
      counts.update(day, (n) => n + 1, ifAbsent: () => 1);
      rows.add(plan);
    }

    return LayoutBuilder(
      builder: (context, limits) {
        final compact = limits.maxWidth < 420;
        final gutter = compact ? 10.0 : 18.0;
        final body = rows.isEmpty
            ? Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(gutter),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: compact
                            ? Colors.transparent
                            : palette.cardSubtle,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(compact ? 3 : 23),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.event_available_outlined,
                              size: compact ? 25 : 32,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              emptyText,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleSmall,
                            ),
                            if (!compact) ...[
                              const SizedBox(height: 5),
                              Text(
                                '可以从添加一项安排开始。',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: palette.textSecondary,
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: onCreate,
                              icon: const Icon(Icons.add_rounded, size: 17),
                              label: const Text('添加计划'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: SizedBox.expand(
                    child: ListView.builder(
                      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 12),
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final row = rows[i];
                        if (row is PlanEntry) {
                          return _AgendaTile(
                            plan: row,
                            compact: compact,
                            onTap: () => onPlan(row),
                          );
                        }
                        final day = row as DateTime;
                        final isToday = DateUtils.isSameDay(today, day);
                        final title = DateLabels.monthDayWithWeekday(day);
                        return Padding(
                          padding: EdgeInsets.only(
                            top: i == 0 ? 2 : 17,
                            bottom: 7,
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: palette.cardSubtle,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      isToday ? '今天 · $title' : title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            color: isToday
                                                ? theme.colorScheme.primary
                                                : palette.textPrimary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${counts[day]} 项',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              );

        if (selected == null) return body;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              color: palette.cardSubtle,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 5, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            DateLabels.monthDayWithWeekday(selected),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${sorted.length} 项计划',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: palette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '添加当天计划',
                      onPressed: onCreate,
                      icon: Icon(
                        Icons.add_rounded,
                        size: 19,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: palette.border),
            Expanded(child: body),
          ],
        );
      },
    );
  }
}

class _AgendaTile extends StatelessWidget {
  const _AgendaTile({
    required this.plan,
    required this.compact,
    required this.onTap,
  });
  final PlanEntry plan;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final theme = Theme.of(context);
    final inactive = plan.status != PlanStatus.pending;
    final schedule = planScheduleHint(context, plan);
    final status = planStatusHint(plan);
    final meta = [
      if (status.isNotEmpty) status,
      if (schedule.isNotEmpty) schedule,
    ].join(' · ');
    final accent = inactive
        ? palette.textTertiary
        : palette.quadrantColor(plan.quadrant.paletteIndex);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: palette.card,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: palette.border.withValues(alpha: 0.65)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 13,
              vertical: compact ? 8 : 10,
            ),
            child: Row(
              children: [
                Text(
                  DateLabels.time(plan.at.toLocal()),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: palette.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                SizedBox(width: compact ? 6 : 10),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: const SizedBox(width: 3, height: 17),
                ),
                SizedBox(width: compact ? 6 : 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        plan.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: inactive
                              ? palette.textTertiary
                              : palette.textPrimary,
                          decoration: plan.isDone
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      if (meta.isNotEmpty)
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: palette.textSecondary,
                          ),
                        ),
                      if (!compact && plan.note.trim().isNotEmpty)
                        Text(
                          plan.note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: palette.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                if (inactive) ...[
                  const SizedBox(width: 5),
                  Icon(
                    plan.isDone
                        ? Icons.check_circle_outline_rounded
                        : Icons.remove_circle_outline_rounded,
                    semanticLabel: status,
                    size: 16,
                    color: palette.textTertiary,
                  ),
                ] else if (!compact) ...[
                  const SizedBox(width: 5),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 17,
                    color: palette.textTertiary,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
