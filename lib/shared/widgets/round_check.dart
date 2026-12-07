import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_motion.dart';
import '../../app/theme/app_palette.dart';

/// 圆形的完成勾选框（比默认 Checkbox 更轻盈）。
class RoundCheck extends StatelessWidget {
  const RoundCheck({
    super.key,
    required this.checked,
    this.size = 22,
    this.accent,
  });

  final bool checked;
  final double size;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final Color activeColor = accent ?? Theme.of(context).colorScheme.primary;

    return AnimatedContainer(
      duration: AppMotion.of(context, AppMotion.quick),
      curve: AppMotion.enter,
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: checked ? activeColor : Colors.transparent,
        border: Border.all(
          color: checked ? activeColor : palette.textTertiary.withValues(alpha: 0.55),
          width: 1.6,
        ),
      ),
      child: AnimatedScale(
        duration: AppMotion.of(context, AppMotion.quick),
        curve: AppMotion.spring,
        scale: checked ? 1 : 0.4,
        child: Icon(
          Icons.check_rounded,
          size: size * 0.62,
          color: Colors.white,
        ),
      ),
    );
  }
}
