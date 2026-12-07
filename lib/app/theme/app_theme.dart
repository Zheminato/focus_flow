import 'package:material_ui/material_ui.dart';

import 'app_motion.dart';
import 'app_palette.dart';
import 'app_typography.dart';

/// 全局尺寸常量，统一圆角与间距，保持视觉一致。
class AppDimens {
  const AppDimens._();

  /// 页面左右内边距
  static const double pagePadding = 20;

  /// 页面底部留白（为悬浮导航栏预留空间，实际还会加上系统手势条高度）
  static const double navBarReservedSpace = 104;

  /// 卡片圆角
  static const double cardRadius = 24;

  /// 小卡片 / 内嵌区域圆角
  static const double smallRadius = 18;

  /// 胶囊圆角
  static const double pillRadius = 999;

  /// 卡片默认内边距
  static const EdgeInsets cardPadding = EdgeInsets.all(20);

  /// 页面内容内边距
  static const EdgeInsets pageInsets = EdgeInsets.fromLTRB(
    pagePadding,
    8,
    pagePadding,
    navBarReservedSpace,
  );
}

/// FocusFlow 主题。
///
/// 采用 Material 3 + [ColorScheme.fromSeed]，主色由用户的主题设置决定
/// （默认是 V0.6.0 起的天青 #7C9DBF），再叠加自定义色板 [AppPalette]，
/// 得到「米白 / 深灰」两套干净克制的配色。
class AppTheme {
  const AppTheme._();

  /// 默认主色种子：天青（与 [ThemePreset.defaultPreset] 一致）
  static const Color seedColor = Color(0xFF7C9DBF);

  /// 默认浅色主题（不跟随用户配色时使用）
  static final ThemeData light = build(Brightness.light, seedColor);

  /// 默认深色主题
  static final ThemeData dark = build(Brightness.dark, seedColor);

  /// 按指定主色生成指定明暗模式的完整主题。
  ///
  /// 一个主色要同时能撑起浅色和深色：这里用 HSL 把「浅色模式的主色」
  /// 压到较深的明度、「深色模式的主色」提到较亮的明度，
  /// 保证文字与背景始终有足够对比度。
  static ThemeData build(Brightness brightness, Color seed) {
    final bool isLight = brightness == Brightness.light;
    final AppPalette palette = AppPalette.fromSeed(seed, brightness);
    final HSLColor hsl = HSLColor.fromColor(seed);
    final double saturation = hsl.saturation.clamp(0.10, 0.45);

    Color tone(double lightness) =>
        HSLColor.fromAHSL(1, hsl.hue, saturation, lightness).toColor();

    final ColorScheme base = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
    );

    final ColorScheme scheme = base.copyWith(
      primary: isLight ? tone(0.34) : tone(0.74),
      onPrimary: isLight ? const Color(0xFFFFFFFF) : tone(0.12),
      primaryContainer: isLight ? tone(0.90) : tone(0.26),
      onPrimaryContainer: isLight ? tone(0.18) : tone(0.90),
      secondary: isLight ? tone(0.45) : tone(0.66),
      onSecondary: isLight ? const Color(0xFFFFFFFF) : tone(0.14),
      secondaryContainer: isLight ? tone(0.92) : tone(0.22),
      onSecondaryContainer: isLight ? tone(0.20) : tone(0.88),
      tertiary: isLight ? const Color(0xFF8A7F6B) : const Color(0xFFC6B9A2),
      onTertiary: isLight ? const Color(0xFFFFFFFF) : const Color(0xFF2A2418),
      surface: palette.background,
      onSurface: palette.textPrimary,
      onSurfaceVariant: palette.textSecondary,
      outline: palette.textTertiary,
      outlineVariant: palette.border,
      surfaceContainerLowest: palette.card,
      surfaceContainerLow: palette.card,
      surfaceContainer: palette.cardSubtle,
      surfaceContainerHigh: palette.cardSubtle,
      surfaceContainerHighest: palette.cardSubtle,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.background,
      splashFactory: InkSparkle.splashFactory,
      extensions: <ThemeExtension<dynamic>>[palette],
      textTheme: AppTypography.textTheme(palette),
      iconTheme: IconThemeData(color: palette.textSecondary, size: 22),
      dividerTheme: DividerThemeData(
        color: palette.border,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: palette.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 17.5,
          fontWeight: FontWeight.w600,
          color: palette.textPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        color: palette.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDimens.cardRadius),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          shape: const StadiumBorder(),
          // 状态过渡（按下 / 抬起 / 禁用）统一走规范里的 quick
          animationDuration: AppMotion.quick,
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          foregroundColor: scheme.primary,
          side: BorderSide(color: palette.border),
          shape: const StadiumBorder(),
          animationDuration: AppMotion.quick,
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          foregroundColor: scheme.primary,
          shape: const StadiumBorder(),
          animationDuration: AppMotion.quick,
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: palette.textSecondary),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: palette.cardSubtle,
        selectedColor: scheme.primaryContainer,
        side: BorderSide.none,
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: palette.textSecondary,
        ),
        secondaryLabelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: scheme.onPrimaryContainer,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        showCheckmark: false,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: palette.cardSubtle,
        isDense: true,
        hintStyle: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w400,
          color: palette.textTertiary,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.smallRadius),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.smallRadius),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.smallRadius),
          borderSide: BorderSide(color: scheme.primary, width: 1.3),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: palette.track,
        circularTrackColor: palette.track,
        linearMinHeight: 6,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: scheme.primary,
        selectionColor: scheme.primary.withValues(alpha: 0.22),
        selectionHandleColor: scheme.primary,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.card,
        modalBackgroundColor: palette.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: true,
        dragHandleColor: palette.border,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isLight ? palette.textPrimary : palette.cardSubtle,
        contentTextStyle: TextStyle(
          fontSize: 13.5,
          color: isLight ? palette.card : palette.textPrimary,
        ),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDimens.smallRadius),
        ),
        insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 112),
      ),
    );
  }
}
