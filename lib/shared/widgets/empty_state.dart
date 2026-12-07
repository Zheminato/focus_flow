import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_palette.dart';
import '../../app/theme/app_theme.dart';

/// 空状态占位：图标 + 标题 + 说明。
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.compact = false,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;

  /// 紧凑模式用于四象限等小空间
  final bool compact;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final double iconBox = compact ? 40 : 60;

    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 4 : 24,
          vertical: compact ? 6 : 28,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: iconBox,
              height: iconBox,
              decoration: BoxDecoration(
                color: palette.cardSubtle,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                icon,
                size: compact ? 19 : 26,
                color: palette.textTertiary,
              ),
            ),
            SizedBox(height: compact ? 8 : 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: compact
                  ? textTheme.labelMedium?.copyWith(color: palette.textSecondary)
                  : textTheme.titleSmall?.copyWith(color: palette.textPrimary),
            ),
            if (message != null && !compact) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(
                  color: palette.textTertiary,
                  height: 1.6,
                ),
              ),
            ],
            if (action != null) ...<Widget>[
              const SizedBox(height: 18),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// 一段柔和的提示条，用于小范围说明文字。
class SoftBanner extends StatelessWidget {
  const SoftBanner({
    super.key,
    required this.message,
    this.icon = Icons.lightbulb_outline_rounded,
  });

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppDimens.smallRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 16, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: palette.textSecondary,
                    height: 1.55,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
