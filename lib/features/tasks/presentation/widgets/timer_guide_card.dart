import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/widgets/app_card.dart';

/// 计时页的首次使用引导。
///
/// 它是一张独立的引导卡，不会伪装成一条计时记录：
/// - 不读任何业务数据，也不会写进专注历史；
/// - 用户建了第一条自己的计时项或点「知道了」后消失（状态存在本地）；
/// - 设置页「查看使用引导」可以把它叫回来。
class TimerGuideCard extends StatelessWidget {
  const TimerGuideCard({super.key, required this.onDismiss});

  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return AppCard(
      showShadow: false,
      color: scheme.primary.withValues(alpha: 0.07),
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.wb_sunny_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  copy.guideTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: palette.textPrimary,
                  ),
                ),
              ),
              IconButton(
                tooltip: copy.guideDismiss,
                onPressed: onDismiss,
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.close_rounded,
                  size: 17,
                  color: palette.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _GuideStep(
            index: 1,
            icon: Icons.add_rounded,
            text: copy.guideStepAdd,
          ),
          const SizedBox(height: 8),
          _GuideStep(
            index: 2,
            icon: Icons.touch_app_outlined,
            text: copy.guideStepLongPress,
          ),
          const SizedBox(height: 8),
          _GuideStep(
            index: 3,
            icon: Icons.play_arrow_rounded,
            text: copy.guideStepStart,
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onDismiss,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                textStyle: const TextStyle(fontSize: 12.5),
              ),
              child: Text(copy.guideDismiss),
            ),
          ),
        ],
      ),
    );
  }
}

class _GuideStep extends StatelessWidget {
  const _GuideStep({
    required this.index,
    required this.icon,
    required this.text,
  });

  final int index;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Row(
      children: <Widget>[
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '$index',
            style: TextStyle(
              fontSize: 10.5,
              height: 1.2,
              fontWeight: FontWeight.w700,
              color: scheme.primary,
            ),
          ),
        ),
        const SizedBox(width: 9),
        Icon(icon, size: 14, color: palette.textTertiary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: palette.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
