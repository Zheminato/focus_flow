import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_palette.dart';

/// 带入场动画的胶囊进度条。
class AppProgressBar extends StatelessWidget {
  const AppProgressBar({
    super.key,
    required this.value,
    this.color,
    this.trackColor,
    this.height = 6,
  });

  /// 0~1
  final double value;
  final Color? color;
  final Color? trackColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final Color foreground = color ?? Theme.of(context).colorScheme.primary;
    final double target = value.clamp(0.0, 1.0);

    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: target),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (BuildContext context, double animatedValue, Widget? child) {
          return LinearProgressIndicator(
            value: animatedValue,
            minHeight: height,
            color: foreground,
            backgroundColor: trackColor ?? palette.track,
          );
        },
      ),
    );
  }
}

/// 小标签（分类 / 象限提示）。
class TagPill extends StatelessWidget {
  const TagPill({
    super.key,
    required this.label,
    this.color,
    this.background,
    this.icon,
    this.trailingIcon,
  });

  final String label;
  final Color? color;
  final Color? background;
  final IconData? icon;

  /// 末尾的小图标，用来暗示这一块可以点（比如首页的目标标签）
  final IconData? trailingIcon;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final Color foreground = color ?? palette.textSecondary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background ?? palette.cardSubtle,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 11, color: foreground),
            const SizedBox(width: 3),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                height: 1.25,
                color: foreground,
              ),
            ),
          ),
          if (trailingIcon != null) ...<Widget>[
            const SizedBox(width: 3),
            Icon(trailingIcon, size: 10, color: foreground),
          ],
        ],
      ),
    );
  }
}
