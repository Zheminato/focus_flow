import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../../app/branding/app_branding.dart';
import '../../../app/branding/launcher_brand.dart';
import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_theme.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/brand_mark.dart';
import '../../../shared/widgets/round_back_button.dart';
import 'widgets/windows_update_card.dart';

/// 关于页。
///
/// 这是给自己用的工具，不需要品牌故事：只保留「叫什么、哪一版、数据在哪、
/// 许可是什么」四件事。任何面向市场的宣传语都不再出现在这里。
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: AppPage(
        padding: const EdgeInsets.fromLTRB(
          AppDimens.pagePadding,
          8,
          AppDimens.pagePadding,
          40,
        ),
        children: <Widget>[
          Row(
            children: <Widget>[
              const RoundBackButton(),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  copy.aboutTitle,
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),
          Center(
            child: BrandMark(
              size: 76,
              showBorder: false,
              background: scheme.primary.withValues(alpha: 0.09),
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              // 桌面叫什么，这里就显示什么
              LauncherBrand.forStyle(CopyScope.controllerOf(context).style)
                  .launcherName,
              textAlign: TextAlign.center,
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              'v${AppBranding.fullVersion}',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w500,
                color: palette.textTertiary,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 26),
          // 技术信息：版本、构建号、包名、数据存在哪
          AppCard(
            showShadow: false,
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
            child: Column(
              children: <Widget>[
                _InfoRow(
                  label: copy.aboutVersionLabel,
                  value: AppBranding.version,
                ),
                Divider(height: 1, color: palette.border),
                _InfoRow(
                  label: copy.aboutBuildLabel,
                  value: AppBranding.buildNumber,
                ),
                Divider(height: 1, color: palette.border),
                _InfoRow(
                  label: copy.aboutStorageLabel,
                  value: copy.aboutStorageValue,
                ),
                Divider(height: 1, color: palette.border),
                _InfoRow(
                  label: copy.aboutPackageLabel,
                  value: AppBranding.androidPackage,
                ),
              ],
            ),
          ),
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) ...[
            const SizedBox(height: 14),
            const WindowsUpdateCard(),
          ],
          const SizedBox(height: 14),
          // 数据说明：必须与代码行为一致，不写没有做的事
          AppCard(
            showShadow: false,
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  copy.aboutDataTitle,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                _Bullet(text: copy.aboutDataLocal),
                const SizedBox(height: 8),
                _Bullet(text: copy.aboutNoAccount),
                const SizedBox(height: 8),
                _Bullet(text: copy.aboutNoCloud),
              ],
            ),
          ),
          const SizedBox(height: 14),
          AppCard(
            showShadow: false,
            onTap: () => showLicensePage(
              context: context,
              applicationName: copy.appNameCn,
              applicationVersion: 'v${AppBranding.fullVersion}',
            ),
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.description_outlined,
                  size: 17,
                  color: palette.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    copy.aboutLicenses,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.3,
                      fontWeight: FontWeight.w500,
                      color: palette.textPrimary,
                    ),
                  ),
                ),
                Text(
                  copy.aboutLicensesValue,
                  style: TextStyle(fontSize: 12, color: palette.textTertiary),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: palette.textTertiary,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 一行「标签 : 值」信息
class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.3,
              color: palette.textSecondary,
            ),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                fontWeight: FontWeight.w500,
                color: palette.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 数据说明里的一条
class _Bullet extends StatelessWidget {
  const _Bullet({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(Icons.check_rounded, size: 14, color: scheme.primary),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              height: 1.55,
              color: palette.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
