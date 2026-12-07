import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_palette.dart';
import '../models/plan_entry.dart';
import '../utils/date_labels.dart';
import 'round_check.dart';

/// 计划行：勾选框 + 标题 + 时间 + 备注 + 象限色点。
///
/// 首页「今日待办」与计划页共用这一行；计时项不在这里出现，
/// 计时项有自己的卡片样式（`TaskCard`）。
class PlanTile extends StatelessWidget {
  const PlanTile({
    super.key,
    required this.plan,
    required this.today,
    required this.onToggle,
    this.showQuadrantDot = true,
    this.showTime = true,
    this.dense = false,
  });

  final PlanEntry plan;

  /// 用于把时间显示成「今天 09:30」
  final DateTime today;

  final VoidCallback onToggle;
  final bool showQuadrantDot;
  final bool showTime;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color quadrantColor =
        palette.quadrantColor(plan.quadrant.paletteIndex);
    final Color titleColor =
        plan.isDone ? palette.textTertiary : palette.textPrimary;
    final double titleSize = dense ? 13 : 14;

    return InkWell(
      onTap: onToggle,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 2,
          vertical: dense ? 9 : 12,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: EdgeInsets.only(top: dense ? 1 : 2),
              child: RoundCheck(
                checked: plan.isDone,
                size: dense ? 18 : 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 180),
                    style: TextStyle(
                      fontSize: titleSize,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                      color: titleColor,
                      decoration: plan.isDone
                          ? TextDecoration.lineThrough
                          : TextDecoration.none,
                      decorationColor: palette.textTertiary,
                    ),
                    child: Text(plan.title, maxLines: 2),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: <Widget>[
                      if (showTime) ...<Widget>[
                        Text(
                          DateLabels.relativeTime(plan.at, today),
                          style: textTheme.labelSmall?.copyWith(
                            color: palette.textTertiary,
                          ),
                        ),
                        if (plan.note.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 6),
                          Container(
                            width: 2.5,
                            height: 2.5,
                            decoration: BoxDecoration(
                              color: palette.textTertiary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                      if (plan.note.isNotEmpty)
                        Flexible(
                          child: Text(
                            plan.note,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelSmall?.copyWith(
                              color: palette.textTertiary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (showQuadrantDot) ...<Widget>[
              const SizedBox(width: 10),
              Container(
                width: 7,
                height: 7,
                margin: EdgeInsets.only(top: dense ? 5 : 6),
                decoration: BoxDecoration(
                  color: quadrantColor,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
