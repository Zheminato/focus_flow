import 'package:material_ui/material_ui.dart';

import 'app_palette.dart';

/// 全局文字样式。
///
/// 统一在这里定义字号、字重与行高，避免各页面各写一套 TextStyle。
class AppTypography {
  const AppTypography._();

  /// 根据当前色板生成 [TextTheme]，保证浅色 / 深色模式下文字颜色自动正确。
  static TextTheme textTheme(AppPalette palette) {
    TextStyle style(
      double size,
      FontWeight weight, {
      double height = 1.35,
      double letterSpacing = 0,
      Color? color,
    }) {
      return TextStyle(
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: letterSpacing,
        color: color ?? palette.textPrimary,
      );
    }

    return TextTheme(
      // 首页问候语等超大标题
      displaySmall: style(30, FontWeight.w700, height: 1.18, letterSpacing: -0.8),
      headlineMedium: style(26, FontWeight.w700, height: 1.2, letterSpacing: -0.6),
      headlineSmall: style(22, FontWeight.w700, height: 1.25, letterSpacing: -0.4),
      // 卡片标题
      titleLarge: style(17.5, FontWeight.w600, height: 1.3, letterSpacing: -0.2),
      titleMedium: style(15, FontWeight.w600, height: 1.35),
      titleSmall: style(13, FontWeight.w600, height: 1.35),
      // 正文
      bodyLarge: style(15, FontWeight.w400, height: 1.55),
      bodyMedium: style(13.5, FontWeight.w400, height: 1.55),
      bodySmall: style(12, FontWeight.w400, height: 1.5),
      // 按钮 / 标签
      labelLarge: style(14, FontWeight.w600, height: 1.2),
      labelMedium: style(12, FontWeight.w500, height: 1.25),
      labelSmall: style(10.5, FontWeight.w500, height: 1.2, letterSpacing: 0.1),
    );
  }

  /// 数字展示专用样式（等宽数字，避免倒计时跳动）。
  static TextStyle numeric({
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w600,
  }) {
    return TextStyle(
      fontSize: size,
      fontWeight: weight,
      height: 1.05,
      letterSpacing: -1,
      color: color,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
  }
}
