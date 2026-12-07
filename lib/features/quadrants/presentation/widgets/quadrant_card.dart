import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/models/quadrant.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../plans/presentation/widgets/plan_summary_labels.dart';

/// 四象限中的单个象限卡片：标题、计划数量、计划列表 / 空状态。
///
/// 这里显示的是「计划」，不是计时项：计时项只在计时页出现。
class QuadrantCard extends StatelessWidget {
  const QuadrantCard({
    super.key,
    required this.quadrant,
    required this.plans,
    required this.today,
    required this.onToggle,
    this.onEdit,
    this.onFocus,
    this.desktop = false,
    this.showGroupHeading = true,
  });

  final Quadrant quadrant;
  final List<PlanEntry> plans;

  /// 用于把计划时间显示成「今天 09:30」
  final DateTime today;

  final ValueChanged<String> onToggle;
  final ValueChanged<PlanEntry>? onEdit;
  final ValueChanged<PlanEntry>? onFocus;
  final bool showGroupHeading;
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);
    final Color accent = showGroupHeading
        ? palette.quadrantColor(quadrant.paletteIndex)
        : Theme.of(context).colorScheme.primary;
    final Color surface = palette.quadrantBackground(quadrant.paletteIndex);

    final marker = Container(
      width: desktop ? 32 : 28,
      height: desktop ? 32 : 28,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(
        showGroupHeading ? quadrant.icon : Icons.view_list_outlined,
        size: desktop ? 18 : 15,
        color: accent,
      ),
    );
    final heading = Text(
      showGroupHeading ? copy.quadrantName(quadrant) : '任务列表',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: desktop ? 16.5 : 12.8,
        height: 1.3,
        fontWeight: desktop ? FontWeight.w700 : FontWeight.w600,
        color: palette.textPrimary,
        letterSpacing: -0.1,
      ),
    );

    final card = Container(
      decoration: BoxDecoration(
        color: desktop ? palette.card : surface,
        borderRadius: BorderRadius.circular(desktop ? 12 : 22),
        border: Border.all(
          color: desktop ? palette.border : accent.withValues(alpha: 0.16),
        ),
      ),
      padding: desktop
          ? const EdgeInsets.fromLTRB(18, 14, 18, 10)
          : const EdgeInsets.fromLTRB(14, 13, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              marker,
              if (desktop) ...<Widget>[
                const SizedBox(width: 9),
                Expanded(child: heading),
                const SizedBox(width: 8),
              ] else
                const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${plans.length}',
                  style: TextStyle(
                    fontSize: desktop ? 12 : 10.5,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                    color: desktop ? palette.textPrimary : accent,
                  ),
                ),
              ),
            ],
          ),
          if (desktop)
            const SizedBox(height: 5)
          else ...<Widget>[const SizedBox(height: 10), heading],
          const SizedBox(height: 2),
          if (showGroupHeading)
            Text(
              copy.quadrantCaption(quadrant),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: desktop ? 12 : 10,
                height: 1.3,
                color: desktop ? palette.textSecondary : palette.textTertiary,
              ),
            ),
          SizedBox(height: desktop ? 8 : 6),
          Expanded(
            child: plans.isEmpty
                ? _QuadrantEmptyState(
                    icon: quadrant.icon,
                    accent: accent,
                    label: copy.quadrantEmpty,
                    desktop: desktop,
                  )
                : ListView.separated(
                    padding: const EdgeInsets.only(top: 2),
                    itemCount: plans.length,
                    separatorBuilder: (_, _) => desktop
                        ? Divider(height: 1, color: palette.border)
                        : const SizedBox.shrink(),
                    itemBuilder: (BuildContext context, int index) {
                      final PlanEntry plan = plans[index];
                      return _QuadrantPlanRow(
                        plan: plan,
                        today: today,
                        desktop: desktop,
                        accent: showGroupHeading
                            ? accent
                            : palette.quadrantColor(plan.quadrant.paletteIndex),
                        onTap: () => onToggle(plan.id),
                        onEdit: onEdit == null ? null : () => onEdit!(plan),
                        onFocus:
                            onFocus != null && plan.status == PlanStatus.pending
                            ? () => onFocus!(plan)
                            : null,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
    if (!desktop || !showGroupHeading) return card;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: [
          card,
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 3,
            child: IgnorePointer(child: ColoredBox(color: accent)),
          ),
        ],
      ),
    );
  }
}

class _QuadrantPlanRow extends StatelessWidget {
  const _QuadrantPlanRow({
    required this.plan,
    required this.today,
    required this.accent,
    required this.onTap,
    required this.onEdit,
    required this.onFocus,
    required this.desktop,
  });

  final PlanEntry plan;
  final DateTime today;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onFocus;
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final done = plan.isDone;
    final dateColor = desktop
        ? Color.lerp(palette.textSecondary, palette.textPrimary, 0.22)
        : palette.textTertiary;
    final dateStyle = TextStyle(
      fontSize: desktop ? 12 : 9.5,
      height: 1.3,
      color: dateColor,
    );
    final title = Text(
      plan.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: desktop ? 14.5 : 11.3,
        height: 1.4,
        fontWeight: FontWeight.w500,
        color: done
            ? (desktop ? palette.textSecondary : palette.textTertiary)
            : palette.textPrimary,
        decoration: done ? TextDecoration.lineThrough : null,
        decorationColor: palette.textTertiary,
      ),
    );
    final date = Text(
      DateLabels.relativeTime(plan.at, today),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: dateStyle,
    );

    if (!desktop) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 5,
                height: 5,
                margin: const EdgeInsets.only(top: 6),
                decoration: BoxDecoration(
                  color: done ? palette.textTertiary : accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title, const SizedBox(height: 1), date],
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Keep the title wide until the row is hovered or gets keyboard focus.
    final due = plan.deadline?.toLocal();
    final recurrence = planRecurrenceHint(context, plan);
    final note = plan.note.trim();
    final titleAction = onEdit == null ? (done ? '恢复未完成' : '标记完成') : '编辑计划';
    return Padding(
      key: ValueKey('quadrant-row-${plan.id}'),
      padding: const EdgeInsets.only(bottom: 4),
      child: _QuadrantRowActions(
        builder: (showActions, setMenuOpen) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconButton(
              key: ValueKey('quadrant-status-${plan.id}'),
              tooltip: done ? '恢复未完成' : '标记完成',
              onPressed: onTap,
              iconSize: 17,
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              color: done ? palette.textSecondary : accent,
              icon: Icon(
                done
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
              ),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: Tooltip(
                message: '$titleAction：${plan.title}',
                child: InkWell(
                  key: ValueKey('quadrant-details-${plan.id}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: onEdit ?? onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 5,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        title,
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 7,
                          runSpacing: 2,
                          children: [
                            date,
                            if (plan.isDone) Text('已完成', style: dateStyle),
                            if (recurrence != null)
                              Text(recurrence, style: dateStyle),
                            if (due != null)
                              Text(
                                '截止 ${DateLabels.monthDay(due)}${plan.deadlineHasTime ? ' ${DateLabels.time(due)}' : ''}',
                                style: dateStyle,
                              ),
                          ],
                        ),
                        if (note.isNotEmpty)
                          Text(
                            note,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: dateStyle,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (showActions) ...[
              if (onFocus != null)
                IconButton(
                  key: ValueKey('quadrant-focus-${plan.id}'),
                  tooltip: '开始专注',
                  onPressed: onFocus,
                  iconSize: 17,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 30,
                    height: 32,
                  ),
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
              SizedBox(
                width: 32,
                height: 32,
                child: PopupMenuButton<_QuadrantAction>(
                  key: ValueKey('quadrant-more-${plan.id}'),
                  tooltip: '更多操作',
                  iconSize: 17,
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.more_horiz_rounded),
                  onOpened: () => setMenuOpen(true),
                  onCanceled: () => setMenuOpen(false),
                  onSelected: (action) {
                    setMenuOpen(false);
                    switch (action) {
                      case _QuadrantAction.edit:
                        onEdit?.call();
                      case _QuadrantAction.updateStatus:
                        onTap();
                      case _QuadrantAction.focus:
                        onFocus?.call();
                    }
                  },
                  itemBuilder: (_) => [
                    if (onEdit != null)
                      const PopupMenuItem(
                        value: _QuadrantAction.edit,
                        child: Text('编辑计划'),
                      ),
                    PopupMenuItem(
                      value: _QuadrantAction.updateStatus,
                      child: Text(done ? '恢复未完成' : '标记完成'),
                    ),
                    if (onFocus != null)
                      const PopupMenuItem(
                        value: _QuadrantAction.focus,
                        child: Text('开始专注'),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum _QuadrantAction { edit, updateStatus, focus }

class _QuadrantRowActions extends StatefulWidget {
  const _QuadrantRowActions({required this.builder});

  final Widget Function(bool showActions, ValueChanged<bool> menuOpen) builder;

  @override
  State<_QuadrantRowActions> createState() => _QuadrantRowActionsState();
}

class _QuadrantRowActionsState extends State<_QuadrantRowActions> {
  bool _hovered = false;
  bool _focused = false;
  bool _menuOpen = false;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (focused) {
      if (mounted && _focused != focused) setState(() => _focused = focused);
    },
    child: MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: widget.builder(_hovered || _focused || _menuOpen, (open) {
        if (mounted && _menuOpen != open) setState(() => _menuOpen = open);
      }),
    ),
  );
}

class _QuadrantEmptyState extends StatelessWidget {
  const _QuadrantEmptyState({
    required this.icon,
    required this.accent,
    required this.label,
    required this.desktop,
  });

  final IconData icon;
  final Color accent;
  final String label;
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (!desktop) ...[
            Icon(icon, size: 17, color: accent.withValues(alpha: 0.45)),
            const SizedBox(height: 6),
          ],
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: TextStyle(
              fontSize: desktop ? 12 : 10,
              height: 1.3,
              color: desktop ? palette.textSecondary : palette.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}
