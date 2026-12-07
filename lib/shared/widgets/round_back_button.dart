import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_palette.dart';
import '../../app/theme/app_theme.dart';

/// 圆形返回按钮，与主题切换按钮保持同一套视觉语言。
class RoundBackButton extends StatelessWidget {
  const RoundBackButton({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    final theme = Theme.of(context);
    final desktop = theme.platform == TargetPlatform.windows;
    final size = desktop ? R2DesktopMetrics.controlHeight : 44.0;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(
        desktop ? R2DesktopMetrics.controlRadius : 22,
      ),
      side: BorderSide(color: palette.border),
    );

    return Tooltip(
      message: '返回',
      child: Material(
        color: palette.card,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: shape,
          hoverColor: desktop ? palette.cardSubtle : null,
          focusColor: desktop ? theme.colorScheme.primaryContainer : null,
          onTap: onTap ?? () => Navigator.of(context).maybePop(),
          child: SizedBox.square(
            dimension: size,
            child: Icon(
              Icons.arrow_back_rounded,
              size: R2DesktopMetrics.iconSize,
              color: palette.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
