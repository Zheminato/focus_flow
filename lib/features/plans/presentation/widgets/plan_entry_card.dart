import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/app_card.dart';
import 'plan_summary_labels.dart';

/// 计划页的一张日程卡片：时间 + 标题 + 备注。
///
/// 计划只是「某天某个时刻要做的事」，没有计时配置、没有完成状态，
/// 这一点与待办卡片刻意区分开。
class PlanEntryCard extends StatelessWidget {
  const PlanEntryCard({
    super.key,
    required this.plan,
    required this.onEdit,
    required this.onDelete,
  });

  final PlanEntry plan;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final AppCopy copy = CopyScope.of(context);
    final schedule = planScheduleHint(context, plan);
    final status = planStatusHint(plan);
    final meta = [
      if (status.isNotEmpty) status,
      if (schedule.isNotEmpty) schedule,
    ].join(' · ');

    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 13, 6, 13),
      onTap: onEdit,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 时间列：一眼看出这条排在哪
          SizedBox(
            width: 46,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  DateLabels.time(plan.at),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                Container(
                  width: 16,
                  height: 2,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  plan.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyLarge?.copyWith(
                    fontSize: 14,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: plan.status == PlanStatus.abandoned
                        ? palette.textTertiary
                        : palette.textPrimary,
                  ),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    meta,
                    style: textTheme.labelSmall?.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                ],
                if (plan.note.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 5),
                  Text(
                    plan.note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 11.5,
                      height: 1.4,
                      color: palette.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          PopupMenuButton<_PlanMenuAction>(
            iconSize: 18,
            padding: EdgeInsets.zero,
            tooltip: '',
            icon: Icon(Icons.more_horiz_rounded, color: palette.textTertiary),
            onSelected: (_PlanMenuAction action) {
              switch (action) {
                case _PlanMenuAction.edit:
                  onEdit();
                case _PlanMenuAction.delete:
                  onDelete();
              }
            },
            itemBuilder: (BuildContext menuContext) {
              return <PopupMenuEntry<_PlanMenuAction>>[
                PopupMenuItem<_PlanMenuAction>(
                  value: _PlanMenuAction.edit,
                  child: Text(copy.planEditTitle),
                ),
                PopupMenuItem<_PlanMenuAction>(
                  value: _PlanMenuAction.delete,
                  child: Text(copy.delete),
                ),
              ];
            },
          ),
        ],
      ),
    );
  }
}

enum _PlanMenuAction { edit, delete }
