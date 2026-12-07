import 'package:material_ui/material_ui.dart';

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

/// V9.1 desktop geometry, shared by the shell and Material controls.
/// These are logical pixels; the Windows runner owns physical window limits.
class R2DesktopMetrics {
  const R2DesktopMetrics._();

  static const double controlRadius = 6;
  static const double cardRadius = 12;
  static const double controlHeight = 36;
  static const double searchStripHeight = 36;
  static const double navExpandedWidth = 208;
  static const double navCompactWidth = 60;
  static const double navCompactBreakpoint = 880;
  static const double iconSize = 20;
  static const double pagePadding = 24;
}

/// FocusFlow 主题。
///
/// 采用 Material 3 + [ColorScheme.fromSeed]，主色由用户的主题设置决定
/// （默认是 V0.6.0 起的天青 #7C9DBF），再叠加自定义色板 [AppPalette]，
/// 得到「米白 / 深灰」两套干净克制的配色。
class AppTheme {
  static ({Color background, Color foreground}) desktopCaptionColors(
    Brightness brightness,
  ) => brightness == Brightness.dark
      ? (
          background: const Color(0xff20242b),
          foreground: const Color(0xffe9edf3),
        )
      : (
          background: const Color(0xfff4f5f7),
          foreground: const Color(0xff252a32),
        );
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
  static ThemeData build(
    Brightness brightness,
    Color seed, {
    bool desktop = false,
  }) {
    final bool isLight = brightness == Brightness.light;
    final AppPalette oldPalette = AppPalette.fromSeed(seed, brightness);
    final palette = desktop
        ? oldPalette.copyWith(
            background: isLight
                ? const Color(0xFFF4F5F7)
                : const Color(0xFF20242B),
            card: isLight ? const Color(0xFFFFFFFF) : const Color(0xFF272C34),
            cardSubtle: isLight
                ? const Color(0xFFF3F5F8)
                : const Color(0xFF303742),
            border: isLight ? const Color(0xFFE4E7EC) : const Color(0xFF3A414C),
            textPrimary: isLight
                ? const Color(0xFF252A32)
                : const Color(0xFFE9EDF3),
            textSecondary: isLight
                ? const Color(0xFF626B79)
                : const Color(0xFFABB4C2),
            textTertiary: isLight
                ? const Color(0xFF697384)
                : const Color(0xFFA2ACBB),
            track: isLight ? const Color(0xFFE8ECF2) : const Color(0xFF3B4553),
          )
        : oldPalette;
    final HSLColor hsl = HSLColor.fromColor(seed);
    final double saturation = hsl.saturation.clamp(0.10, 0.45);

    Color tone(double lightness) =>
        HSLColor.fromAHSL(1, hsl.hue, saturation, lightness).toColor();

    final ColorScheme base = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
    );

    final r2Accent = seed == seedColor
        ? (isLight ? const Color(0xFF426B9F) : const Color(0xFFA0BCE4))
        : tone(isLight ? 0.34 : 0.74);
    final r2Selected = seed == seedColor
        ? (isLight ? const Color(0xFFE5EDF8) : const Color(0xFF35465E))
        : tone(isLight ? 0.90 : 0.26);
    final OutlinedBorder buttonShape = desktop
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(R2DesktopMetrics.controlRadius),
          )
        : const StadiumBorder();
    final ColorScheme scheme = base.copyWith(
      primary: desktop ? r2Accent : (isLight ? tone(0.34) : tone(0.74)),
      onPrimary: isLight ? const Color(0xFFFFFFFF) : tone(0.12),
      primaryContainer: desktop
          ? r2Selected
          : (isLight ? tone(0.90) : tone(0.26)),
      error: desktop
          ? (isLight ? const Color(0xFFB94747) : const Color(0xFFF1A1A1))
          : base.error,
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

    final inputRadius = BorderRadius.circular(
      desktop ? R2DesktopMetrics.controlRadius : AppDimens.smallRadius,
    );
    final inputOutline = desktop
        ? BorderSide(color: palette.border)
        : BorderSide.none;
    final desktopDialogShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(R2DesktopMetrics.cardRadius),
      side: BorderSide(color: palette.border),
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
      iconTheme: IconThemeData(
        color: palette.textSecondary,
        size: desktop ? R2DesktopMetrics.iconSize : 22,
      ),
      dialogTheme: desktop
          ? DialogThemeData(
              backgroundColor: palette.card,
              surfaceTintColor: Colors.transparent,
              elevation: 6,
              shape: desktopDialogShape,
            )
          : null,
      datePickerTheme: desktop
          ? DatePickerThemeData(
              backgroundColor: palette.card,
              surfaceTintColor: Colors.transparent,
              shape: desktopDialogShape,
            )
          : null,
      timePickerTheme: desktop
          ? TimePickerThemeData(
              backgroundColor: palette.card,
              shape: desktopDialogShape,
            )
          : null,
      popupMenuTheme: desktop
          ? PopupMenuThemeData(
              color: palette.card,
              surfaceTintColor: Colors.transparent,
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: inputRadius,
                side: BorderSide(color: palette.border),
              ),
            )
          : null,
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
          borderRadius: BorderRadius.circular(
            desktop ? R2DesktopMetrics.cardRadius : AppDimens.cardRadius,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: Size(0, desktop ? R2DesktopMetrics.controlHeight : 52),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          shape: buttonShape,
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: Size(0, desktop ? R2DesktopMetrics.controlHeight : 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          foregroundColor: scheme.primary,
          side: BorderSide(color: palette.border),
          shape: buttonShape,
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          foregroundColor: scheme.primary,
          shape: buttonShape,
          textStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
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
        fillColor: desktop ? palette.card : palette.cardSubtle,
        isDense: true,
        hintStyle: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w400,
          color: palette.textTertiary,
        ),
        contentPadding: EdgeInsets.symmetric(
          horizontal: desktop ? 12 : 16,
          vertical: desktop ? 10 : 15,
        ),
        border: OutlineInputBorder(
          borderRadius: inputRadius,
          borderSide: inputOutline,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: inputRadius,
          borderSide: inputOutline,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: inputRadius,
          borderSide: BorderSide(
            color: scheme.primary,
            width: desktop ? 2 : 1.3,
          ),
        ),
        errorBorder: desktop
            ? OutlineInputBorder(
                borderRadius: inputRadius,
                borderSide: BorderSide(color: scheme.error),
              )
            : null,
        focusedErrorBorder: desktop
            ? OutlineInputBorder(
                borderRadius: inputRadius,
                borderSide: BorderSide(color: scheme.error, width: 2),
              )
            : null,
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
        showDragHandle: !desktop,
        dragHandleColor: palette.border,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(desktop ? R2DesktopMetrics.cardRadius : 28),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isLight ? palette.textPrimary : palette.cardSubtle,
        actionTextColor: isLight ? palette.card : palette.textPrimary,
        contentTextStyle: TextStyle(
          fontSize: 13.5,
          color: isLight ? palette.card : palette.textPrimary,
        ),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: inputRadius),
        insetPadding: desktop
            ? const EdgeInsets.fromLTRB(24, 0, 24, 20)
            : const EdgeInsets.fromLTRB(20, 0, 20, 112),
      ),
    );
  }
}
