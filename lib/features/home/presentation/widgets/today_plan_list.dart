import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/empty_state.dart';
import '../../../../shared/widgets/motion.dart';
import '../../../../shared/widgets/plan_tile.dart';

/// 今日计划列表：一个卡片内纵向排列，用细分割线分隔。
class TodayPlanList extends StatelessWidget {
  const TodayPlanList({
    super.key,
    required this.plans,
    required this.today,
    required this.onToggle,
    this.minHeight,
  });

  final List<PlanEntry> plans;

  /// 用于把计划时间显示成「今天 09:30」
  final DateTime today;

  final ValueChanged<String> onToggle;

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
              // 首屏逐条淡入：列表是一次性装配好的，错峰只发生在首次构建，
              // 之后勾选、改标题都不会重播。
              MotionListItem(
                index: i,
                child: PlanTile(
                  plan: plans[i],
                  today: today,
                  onToggle: () => onToggle(plans[i].id),
                ),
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
