import 'package:material_ui/material_ui.dart';

import '../../app/branding/launcher_brand.dart';
import '../../app/copy/copy_provider.dart';
import '../../app/theme/app_palette.dart';

/// 应用内的品牌 Logo。
///
/// 图标跟着当前文案风格走：简约理性是「坐看云起时」的云文档，摆烂文学
/// 还是原来那颗番茄。两边都用透明背景、四周留白的版本，放在圆底上都干净。
/// 如果不传 [asset]，就按 [CopyScope] 里的风格自动取。
class BrandMark extends StatelessWidget {
  const BrandMark({
    super.key,
    this.size = 48,
    this.background,
    this.showBorder = true,
    this.asset,
    this.semanticLabel,
  });

  final double size;

  /// 圆形底的填充色，默认使用卡片的次级底色
  final Color? background;

  final bool showBorder;

  /// 指定图片资源；为空时跟随当前风格
  final String? asset;

  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final LauncherBrand brand =
        LauncherBrand.forStyle(CopyScope.controllerOf(context).style);

    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.08),
      decoration: BoxDecoration(
        color: background ?? palette.cardSubtle,
        shape: BoxShape.circle,
        border: showBorder
            ? Border.all(color: palette.border.withValues(alpha: 0.9))
            : null,
      ),
      child: Image.asset(
        asset ?? brand.markAssetFor(Theme.of(context).brightness),
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        semanticLabel: semanticLabel ?? '${brand.launcherName} Logo',
      ),
    );
  }
}
