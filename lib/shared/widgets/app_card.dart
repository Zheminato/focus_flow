import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_palette.dart';
import '../../app/theme/app_theme.dart';

/// 通用卡片容器：统一圆角、描边与轻微阴影。
///
/// 全站卡片都通过它渲染，改一处即可统一视觉。
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = AppDimens.cardPadding,
    this.color,
    this.radius = AppDimens.cardRadius,
    this.onTap,
    this.onLongPress,
    this.showBorder = true,
    this.showShadow = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final double radius;
  final VoidCallback? onTap;

  /// 长按（V0.4.0 起用于「长按卡片进入编辑」）
  final VoidCallback? onLongPress;
  final bool showBorder;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ThemeData theme = Theme.of(context);
    final bool desktop = theme.platform == TargetPlatform.windows;
    final BorderRadius shape = BorderRadius.circular(
      desktop && radius == AppDimens.cardRadius
          ? R2DesktopMetrics.cardRadius
          : radius,
    );

    Widget content = Ink(
      decoration: BoxDecoration(
        color: color ?? palette.card,
        borderRadius: shape,
        border: showBorder ? Border.all(color: palette.border) : null,
      ),
      child: Padding(padding: padding, child: child),
    );

    if (onTap != null || onLongPress != null) {
      content = InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: shape,
        hoverColor: desktop ? palette.cardSubtle : null,
        focusColor: desktop
            ? theme.colorScheme.primary.withValues(alpha: 0.12)
            : null,
        child: content,
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: showShadow && !desktop
            ? <BoxShadow>[
                BoxShadow(
                  color: palette.shadow,
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                  spreadRadius: -12,
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: content,
      ),
    );
  }
}
