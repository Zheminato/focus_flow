import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_palette.dart';

/// 页面顶部标题区：大标题 + 一行说明 + 右侧操作位。
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  subtitle!,
                  // 标题行右侧要塞搜索框和动作按钮，副标题只剩很窄的空间：
                  // 允许它省略，但绝不许折成两行把标题区撑高。
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...<Widget>[
          const SizedBox(width: 12),
          Padding(padding: const EdgeInsets.only(top: 2), child: trailing),
        ],
      ],
    );
  }
}

/// 内容分组标题，例如「今日待办」「专注趋势」。
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.badge,
    this.trailing,
    this.trailingText,
    this.onTrailingTap,
  });

  final String title;

  /// 标题右侧的小徽标（例如 2/5）
  final Widget? badge;
  final Widget? trailing;
  final String? trailingText;
  final VoidCallback? onTrailingTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Row(
      children: <Widget>[
        Text(title, style: textTheme.titleLarge),
        if (badge != null) ...<Widget>[
          const SizedBox(width: 8),
          badge!,
        ],
        const Spacer(),
        if (trailing != null)
          trailing!
        else if (trailingText != null)
          TextButton(
            onPressed: onTrailingTap,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(trailingText!),
                const SizedBox(width: 2),
                const Icon(Icons.chevron_right_rounded, size: 16),
              ],
            ),
          ),
      ],
    );
  }
}
