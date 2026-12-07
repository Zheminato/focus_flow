import 'package:material_ui/material_ui.dart';

import '../../app/copy/app_copy.dart';
import '../../app/copy/copy_provider.dart';
import '../../app/state/app_scope.dart';
import '../../app/theme/app_motion.dart';
import '../../app/theme/app_palette.dart';

/// 浅色 / 深色主题切换按钮（放在各页面右上角，切换后全站同步）。
class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    return Tooltip(
      message: isDark ? copy.themeToLightTooltip : copy.themeToDarkTooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => ThemeScope.of(context).toggle(
          Theme.of(context).brightness,
        ),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: palette.card,
            shape: BoxShape.circle,
            border: Border.all(color: palette.border),
          ),
          child: AnimatedSwitcher(
            duration: AppMotion.of(context, AppMotion.base),
            switchInCurve: AppMotion.spring,
            switchOutCurve: AppMotion.exit,
            transitionBuilder: (Widget child, Animation<double> animation) {
              return RotationTransition(
                turns: Tween<double>(begin: 0.75, end: 1).animate(animation),
                child: FadeTransition(opacity: animation, child: child),
              );
            },
            child: Icon(
              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              key: ValueKey<bool>(isDark),
              size: 20,
              color: palette.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
