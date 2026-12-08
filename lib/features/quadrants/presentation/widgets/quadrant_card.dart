import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_motion.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/models/quadrant.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/motion.dart';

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
  });

  final Quadrant quadrant;
  final List<PlanEntry> plans;

  /// 用于把计划时间显示成「今天 09:30」
  final DateTime today;

  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);
    final Color accent = palette.quadrantColor(quadrant.paletteIndex);
    final Color surface = palette.quadrantBackground(quadrant.paletteIndex);

    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: accent.withValues(alpha: 0.16)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(quadrant.icon, size: 15, color: accent),
              ),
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
                    fontSize: 10.5,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            copy.quadrantName(quadrant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.8,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: palette.textPrimary,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            copy.quadrantCaption(quadrant),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              height: 1.3,
              color: palette.textTertiary,
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: plans.isEmpty
                ? _QuadrantEmptyState(
                    icon: quadrant.icon,
                    accent: accent,
                    label: copy.quadrantEmpty,
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2),
                    itemCount: plans.length,
                    itemBuilder: (BuildContext context, int index) {
                      final PlanEntry plan = plans[index];
                      return MotionListItem(
                        index: index,
                        child: _QuadrantPlanRow(
                          plan: plan,
                          today: today,
                          accent: accent,
                          onTap: () => onToggle(plan.id),
                        ),
                      );
                    },
                  ),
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
  });

  final PlanEntry plan;
  final DateTime today;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);
    final bool done = plan.isDone;

    return MotionPressTint(
      radius: 8,
      child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AnimatedContainer(
              duration: AppMotion.of(context, AppMotion.quick),
              curve: AppMotion.standard,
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
                children: <Widget>[
                  // 标题样式直接挂在 Text 上：已完成时它带删除线，
                  // 既有测试与快照都按这个读，不额外套 AnimatedDefaultTextStyle。
                  Text(
                    plan.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.3,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                      color: done ? palette.textTertiary : palette.textPrimary,
                      decoration: done ? TextDecoration.lineThrough : null,
                      decorationColor: palette.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    // 未安排任务的 at 只是创建时刻的占位，显示成「今天 09:30」
                    // 会骗人，这里直接写「未安排」。
                    plan.scheduled
                        ? DateLabels.relativeTime(plan.at, today)
                        : copy.plansUnscheduledTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      height: 1.3,
                      color: palette.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ));
  }
}

class _QuadrantEmptyState extends StatelessWidget {
  const _QuadrantEmptyState({
    required this.icon,
    required this.accent,
    required this.label,
  });

  final IconData icon;
  final Color accent;
  final String label;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 17, color: accent.withValues(alpha: 0.45)),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: TextStyle(
              fontSize: 10,
              height: 1.3,
              color: palette.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}
