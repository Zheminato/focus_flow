import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../plans/presentation/widgets/plan_quick_actions.dart';
import '../../../plans/presentation/widgets/plan_summary_labels.dart';
import '../../../plans/presentation/widgets/planner_interactions.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/empty_state.dart';
import '../../../../shared/widgets/plan_tile.dart';

/// 今日计划列表：一个卡片内纵向排列，用细分割线分隔。
class TodayPlanList extends StatelessWidget {
  const TodayPlanList({
    super.key,
    required this.plans,
    required this.today,
    required this.actions,
    this.minHeight,
  });

  final List<PlanEntry> plans;

  /// 用于把计划时间显示成「今天 09:30」
  final DateTime today;

  final PlannerInteractions actions;

  /// 平板两列布局下给一个最小高度，卡片才不会缩成一张薄片，
  /// 让左右两列的底边大致落在同一条线上。
  final double? minHeight;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);

    if (plans.isEmpty) {
      return AppCard(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight ?? 0),
          child: Center(
            child: EmptyState(
              icon: Icons.event_note_rounded,
              title: copy.homeTaskEmptyTitle,
              message: copy.homeTaskEmptyMessage,
            ),
          ),
        ),
      );
    }

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      // minHeight 也要管「有计划」这一支：只给空状态设最小高度的话，
      // 加进第一件事之后卡片会从 280 一下缩到 90，跟左边那一列高低差一截。
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight ?? 0),
        child: Column(
          children: <Widget>[
            for (int i = 0; i < plans.length; i++) ...<Widget>[
              _EditableTodayPlanRow(
                key: ValueKey(plans[i].id),
                plan: plans[i],
                today: today,
                actions: actions,
              ),
              if (i != plans.length - 1)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: 36,
                  color: palette.border.withValues(alpha: 0.8),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EditableTodayPlanRow extends StatelessWidget {
  const _EditableTodayPlanRow({
    super.key,
    required this.plan,
    required this.today,
    required this.actions,
  });

  final PlanEntry plan;
  final DateTime today;
  final PlannerInteractions actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final isPending = plan.status == PlanStatus.pending;
    void edit() => actions.openEditor(plan.at, plan: plan);
    final details = [
      DateLabels.relativeTime(plan.at, today),
      if (planScheduleHint(context, plan).isNotEmpty) planScheduleHint(context, plan),
      if (planStatusHint(plan).isNotEmpty) planStatusHint(plan),
      if (plan.note.isNotEmpty) plan.note,
    ].join(' · ');
    return Row(
      children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: edit,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    plan.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: isPending
                          ? palette.textPrimary
                          : palette.textSecondary,
                      fontWeight: FontWeight.w600,
                      decoration: plan.isDone
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    details,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: palette.textSecondary,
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
          onStatus: (status) => actions.setStatus(plan, status),
          onReschedule: (date) => actions.reschedule(plan, date),
          onEdit: edit,
          onEditSeries: plan.isOccurrence
              ? () => actions.openSeriesEditor(plan)
              : null,
        ),
      ],
    );
  }
}
