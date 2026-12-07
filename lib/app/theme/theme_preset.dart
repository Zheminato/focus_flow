import 'package:material_ui/material_ui.dart';

/// 主题配色预设。
///
/// 只决定「主色种子」，具体配色由 [AppTheme] 用 Material 3 的
/// `ColorScheme.fromSeed` 派生，深浅两套模式各自生成。
///
/// 为什么是这几个：都是低饱和、偏自然的颜色，能撑住长时间使用而不刺眼；
/// 数量控制在 6 个，不做皮肤市场。
enum ThemePreset {
  /// 青瓷：安静、清爽（V0.1 起的旧默认色，保留给老用户）
  serene('serene', Color(0xFF789889)),

  /// 薄荷：清新、明亮
  mint('mint', Color(0xFF7FAF8D)),

  /// 天青：温柔、轻盈（V0.6.0 起的默认配色）
  sky('sky', Color(0xFF7C9DBF)),

  /// 暖杏：温暖、柔和
  apricot('apricot', Color(0xFFC89A6B)),

  /// 藤紫：安静、柔和
  wisteria('wisteria', Color(0xFF9A8DB8)),

  /// 石墨：克制、简洁
  graphite('graphite', Color(0xFF7C8480));

  const ThemePreset(this.storageValue, this.seed);

  /// 全新安装的默认配色：天青。
  ///
  /// 单独抽出来是因为「默认值」散落在控制器构造、存储回落、主题兜底三处，
  /// 写死三遍迟早改漏一处。
  static const ThemePreset defaultPreset = ThemePreset.sky;

  /// 本地存储用的字符串（改动会影响老用户的设置）
  final String storageValue;

  /// 主色种子
  final Color seed;

  /// 从存储值还原，非法值回落到 [defaultPreset]
  static ThemePreset fromStorage(String? value) {
    for (final ThemePreset preset in ThemePreset.values) {
      if (preset.storageValue == value) {
        return preset;
      }
    }
    return defaultPreset;
  }
}
