import 'package:material_ui/material_ui.dart';

/// 应用自定义色板。
///
/// [ColorScheme] 只能表达 Material 的通用语义色，而 FocusFlow 还需要
/// 「卡片底色 / 细分隔线 / 四象限配色 / 首页渐变」等业务语义色，
/// 因此通过 [ThemeExtension] 扩展一套可随主题切换的色板。
///
/// 使用方式：`AppPalette.of(context).card`
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.background,
    required this.card,
    required this.cardSubtle,
    required this.border,
    required this.shadow,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.heroGradient,
    required this.heroForeground,
    required this.heroMuted,
    required this.track,
    required this.quadrantAccent,
    required this.quadrantSurface,
  });

  /// 页面背景（浅色：米白；深色：低饱和深灰绿）
  final Color background;

  /// 卡片底色
  final Color card;

  /// 卡片内部的次级区域底色（输入框、标签底等）
  final Color cardSubtle;

  /// 描边 / 细分割线
  final Color border;

  /// 阴影颜色（已带透明度）
  final Color shadow;

  /// 主文字
  final Color textPrimary;

  /// 次要文字
  final Color textSecondary;

  /// 三级文字（占位、辅助说明）
  final Color textTertiary;

  /// 首页专注卡片渐变（自上而下）
  final List<Color> heroGradient;

  /// 渐变卡片上的主文字
  final Color heroForeground;

  /// 渐变卡片上的次级文字（已带透明度）
  final Color heroMuted;

  /// 进度条底槽
  final Color track;

  /// 四象限强调色，顺序：重要紧急 / 重要不紧急 / 紧急不重要 / 都不
  final List<Color> quadrantAccent;

  /// 四象限卡片底色，与 [quadrantAccent] 一一对应
  final List<Color> quadrantSurface;

  /// 浅色模式色板
  static const AppPalette light = AppPalette(
    background: Color(0xFFF7F5EF),
    card: Color(0xFFFFFFFF),
    cardSubtle: Color(0xFFF3F1E9),
    border: Color(0xFFE9E5D9),
    shadow: Color(0x12000000),
    textPrimary: Color(0xFF2B332D),
    textSecondary: Color(0xFF6E7A72),
    textTertiary: Color(0xFF9BA59D),
    heroGradient: <Color>[Color(0xFF6E9080), Color(0xFF4C6A5A)],
    heroForeground: Color(0xFFFFFFFF),
    heroMuted: Color(0xB3FFFFFF),
    track: Color(0xFFEDEAE0),
    quadrantAccent: <Color>[
      Color(0xFFCE7F6D),
      Color(0xFF6F9080),
      Color(0xFF7593B2),
      Color(0xFFA29A87),
    ],
    quadrantSurface: <Color>[
      Color(0xFFFBEDE8),
      Color(0xFFEBF2EC),
      Color(0xFFEBF1F7),
      Color(0xFFF4F1EA),
    ],
  );

  /// 深色模式色板
  static const AppPalette dark = AppPalette(
    background: Color(0xFF161B18),
    card: Color(0xFF1F2521),
    cardSubtle: Color(0xFF262D28),
    border: Color(0xFF2C342E),
    shadow: Color(0x66000000),
    textPrimary: Color(0xFFE6EAE4),
    textSecondary: Color(0xFF9DAAA0),
    textTertiary: Color(0xFF76837A),
    heroGradient: <Color>[Color(0xFF3E5A4A), Color(0xFF293D32)],
    heroForeground: Color(0xFFF2F7F1),
    heroMuted: Color(0xB3F2F7F1),
    track: Color(0xFF2B332D),
    quadrantAccent: <Color>[
      Color(0xFFE09C8A),
      Color(0xFF93B5A2),
      Color(0xFF93B0CC),
      Color(0xFFBFB49D),
    ],
    quadrantSurface: <Color>[
      Color(0xFF33251F),
      Color(0xFF22302A),
      Color(0xFF212C36),
      Color(0xFF2C2923),
    ],
  );

  /// 按主色种子派生一套色板。
  ///
  /// 只动「跟主色有关」的部分：页面底色、卡片、描边、进度条底槽与首页渐变；
  /// 正文与次要文字保持中性灰，保证任何主色下都读得清。
  /// 四象限的四个颜色是语义色（重要紧急 / 重要不紧急 …），不随主题变化。
  factory AppPalette.fromSeed(Color seed, Brightness brightness) {
    final bool isLight = brightness == Brightness.light;
    final AppPalette base = isLight ? AppPalette.light : AppPalette.dark;
    final HSLColor hsl = HSLColor.fromColor(seed);
    // 饱和度压在一个较窄的区间里：既能让浅色主色（如暖杏）不发灰，
    // 又不会把渐变卡片做成荧光色
    final double saturation = hsl.saturation.clamp(0.12, 0.45);

    return base.copyWith(
      background: Color.lerp(base.background, seed, isLight ? 0.05 : 0.07),
      card: Color.lerp(base.card, seed, isLight ? 0.012 : 0.04),
      cardSubtle: Color.lerp(base.cardSubtle, seed, isLight ? 0.035 : 0.05),
      border: Color.lerp(base.border, seed, 0.10),
      track: Color.lerp(base.track, seed, isLight ? 0.08 : 0.10),
      heroGradient: <Color>[
        HSLColor.fromAHSL(
          1,
          hsl.hue,
          saturation,
          isLight ? 0.43 : 0.25,
        ).toColor(),
        HSLColor.fromAHSL(
          1,
          hsl.hue,
          saturation,
          isLight ? 0.31 : 0.16,
        ).toColor(),
      ],
    );
  }

  /// 读取当前主题下的色板，未注册时回退到浅色。
  static AppPalette of(BuildContext context) {
    return Theme.of(context).extension<AppPalette>() ?? light;
  }

  /// 某个象限的强调色（0~3）
  Color quadrantColor(int index) =>
      index == 4 ? textSecondary : quadrantAccent[index.clamp(0, 3)];

  /// 某个象限的卡片底色（0~3）
  Color quadrantBackground(int index) => index == 4
      ? textSecondary.withValues(alpha: 0.08)
      : quadrantSurface[index.clamp(0, 3)];

  /// 与当前主色协调的一组图表颜色。
  ///
  /// 不引图表库，也没有额外的配色表：直接以首页渐变的主色为基准，
  /// 在色相环上取几个相邻色，再按明暗模式调整亮度。
  /// 「其他」这类中性块由调用方改用文字灰，不占用这里的颜色。
  List<Color> chartColors(int count) {
    if (count <= 0) {
      return const <Color>[];
    }
    final HSLColor base = HSLColor.fromColor(heroGradient.first);
    final bool isLight = background.computeLuminance() > 0.5;
    const List<double> offsets = <double>[0, 38, -34, 78, -66, 120];
    return List<Color>.generate(count, (int index) {
      final double hue = (base.hue + offsets[index % offsets.length]) % 360;
      final double saturation = base.saturation.clamp(0.22, 0.55);
      // 每绕一圈就换一档亮度，颜色用完了也不会和前面的完全一样
      final int cycle = index ~/ offsets.length;
      final double lightness = isLight
          ? (0.42 + cycle * 0.10).clamp(0.30, 0.62)
          : (0.62 - cycle * 0.09).clamp(0.45, 0.72);
      return HSLColor.fromAHSL(1, hue, saturation, lightness).toColor();
    }, growable: false);
  }

  @override
  AppPalette copyWith({
    Color? background,
    Color? card,
    Color? cardSubtle,
    Color? border,
    Color? shadow,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    List<Color>? heroGradient,
    Color? heroForeground,
    Color? heroMuted,
    Color? track,
    List<Color>? quadrantAccent,
    List<Color>? quadrantSurface,
  }) {
    return AppPalette(
      background: background ?? this.background,
      card: card ?? this.card,
      cardSubtle: cardSubtle ?? this.cardSubtle,
      border: border ?? this.border,
      shadow: shadow ?? this.shadow,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      heroGradient: heroGradient ?? this.heroGradient,
      heroForeground: heroForeground ?? this.heroForeground,
      heroMuted: heroMuted ?? this.heroMuted,
      track: track ?? this.track,
      quadrantAccent: quadrantAccent ?? this.quadrantAccent,
      quadrantSurface: quadrantSurface ?? this.quadrantSurface,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) {
      return this;
    }
    return AppPalette(
      background: Color.lerp(background, other.background, t)!,
      card: Color.lerp(card, other.card, t)!,
      cardSubtle: Color.lerp(cardSubtle, other.cardSubtle, t)!,
      border: Color.lerp(border, other.border, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      heroGradient: _lerpColors(heroGradient, other.heroGradient, t),
      heroForeground: Color.lerp(heroForeground, other.heroForeground, t)!,
      heroMuted: Color.lerp(heroMuted, other.heroMuted, t)!,
      track: Color.lerp(track, other.track, t)!,
      quadrantAccent: _lerpColors(quadrantAccent, other.quadrantAccent, t),
      quadrantSurface: _lerpColors(quadrantSurface, other.quadrantSurface, t),
    );
  }

  static List<Color> _lerpColors(List<Color> a, List<Color> b, double t) {
    return List<Color>.generate(
      a.length,
      (int i) => Color.lerp(a[i], b[i.clamp(0, b.length - 1)], t)!,
      growable: false,
    );
  }
}
