import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/state/app_scope.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/models/tag.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/app_card.dart';

/// 计划页的一张日程卡片：时间 + 标题 + 标记 + 备注。
///
/// 计划只是「某天某个时刻要做的事」，没有计时配置，
/// 这一点与待办卡片刻意区分开。
///
/// V1.1.0 起卡片右侧会带几个小标记：重复、时间段、提醒、归档，
/// 都是在不增加一行文字的前提下能一眼看出来的信息。
class PlanEntryCard extends StatelessWidget {
  const PlanEntryCard({
    super.key,
    required this.plan,
    required this.onEdit,
    required this.onDelete,
    this.onArchive,
    this.onRestore,
    this.dragHandle = false,
  });

  final PlanEntry plan;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  /// 归档（也可当作「移出归档」，取决于 [plan] 当前状态）
  final VoidCallback? onArchive;

  /// 从归档里恢复
  final VoidCallback? onRestore;

  /// 是否显示左侧拖拽把手（未安排任务区用）
  final bool dragHandle;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final AppCopy copy = CopyScope.of(context);

    final String timeText = plan.allDay
        ? copy.plansAllDayLabel
        : DateLabels.time(plan.at);
    final String? spanText = plan.hasSpan && !plan.allDay
        ? DateLabels.time(plan.endAt!)
        : null;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 13, 6, 13),
      onTap: onEdit,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (dragHandle)
            Padding(
              padding: const EdgeInsets.only(right: 4, top: 1),
              child: Icon(
                Icons.drag_indicator_rounded,
                size: 16,
                color: palette.textTertiary,
              ),
            ),
          // 时间列：一眼看出这条排在哪
          SizedBox(
            width: 46,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  timeText,
                  style: TextStyle(
                    fontSize: plan.allDay ? 11.5 : 13,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                if (spanText != null)
                  Text(
                    spanText,
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.2,
                      color: palette.textTertiary,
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
                    color: palette.textPrimary,
                    decoration: plan.isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (_tags(context).isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Wrap(spacing: 5, runSpacing: 4, children: _tags(context)),
                ],
                if (_badges(copy).isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Wrap(spacing: 5, runSpacing: 4, children: _badges(copy)),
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
                case _PlanMenuAction.archive:
                  onArchive?.call();
                case _PlanMenuAction.restore:
                  // 归档是切换式的：同一个回调负责「收起来」和「放回去」
                  (onRestore ?? onArchive)?.call();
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
                if (onArchive != null)
                  PopupMenuItem<_PlanMenuAction>(
                    value: plan.archived
                        ? _PlanMenuAction.restore
                        : _PlanMenuAction.archive,
                    child: Text(
                      plan.archived
                          ? copy.plansRestoreAction
                          : copy.plansArchiveAction,
                    ),
                  ),
                if (onRestore != null && !plan.archived)
                  PopupMenuItem<_PlanMenuAction>(
                    value: _PlanMenuAction.restore,
                    child: Text(copy.plansRestoreAction),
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

  /// 计划标签：一个小色点 + 名字，颜色与日历上的任务条一致
  List<Widget> _tags(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final List<Widget> chips = <Widget>[];
    for (final String tagId in plan.tagIds) {
      final Tag? tag = AppScope.of(context).tagById(tagId);
      if (tag == null) {
        continue;
      }
      chips.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: tag.displayColor.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: tag.displayColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                tag.name,
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.2,
                  fontWeight: FontWeight.w500,
                  color: palette.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return chips;
  }

  List<Widget> _badges(AppCopy copy) {
    final List<Widget> badges = <Widget>[];
    if (plan.isRecurring) {
      badges.add(
        _Badge(icon: Icons.repeat_rounded, label: copy.planSheetRepeatLabel),
      );
    }
    if (plan.remindBeforeMinutes >= 0) {
      badges.add(
        _Badge(
          icon: Icons.notifications_active_outlined,
          label: copy.planSheetRemindLead(plan.remindBeforeMinutes),
        ),
      );
    } else if (plan.remindDue) {
      badges.add(
        _Badge(
          icon: Icons.notifications_outlined,
          label: copy.planSheetRemindDue,
        ),
      );
    }
    if (plan.archived) {
      badges.add(
        _Badge(
          icon: Icons.inventory_2_outlined,
          label: copy.plansArchiveAction,
        ),
      );
    }
    return badges;
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 11, color: palette.textTertiary),
        const SizedBox(width: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            height: 1.2,
            color: palette.textTertiary,
          ),
        ),
      ],
    );
  }
}

enum _PlanMenuAction { edit, archive, restore, delete }
