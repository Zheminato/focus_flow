import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/theme_preset.dart';

/// 主题控制器：负责明暗模式、主题配色预设、自定义主色，并保存用户选择。
///
/// 三个维度互相独立：
/// - [mode]：浅色 / 深色 / 跟随系统；
/// - [preset]：6 个配色预设；
/// - 自定义主色：一旦选了自定义颜色，[seedColor] 就用它，预设只作为「退路」保留。
///
/// 主题与文案风格互不影响：切换风格不会改主题，改主题也不会改文案。
class ThemeController extends ChangeNotifier {
  ThemeController({
    ThemeMode initialMode = ThemeMode.system,
    ThemePreset initialPreset = ThemePreset.defaultPreset,
    Color? initialCustomColor,
    bool useCustom = false,
  }) : _mode = initialMode,
       _preset = initialPreset,
       _customColor = initialCustomColor,
       _useCustom = useCustom && initialCustomColor != null;

  /// 明暗模式的存储 key（沿用 V0.1.0 的键名，老用户的设置不会丢）
  static const String prefsKey = 'focus_flow.theme_mode';

  /// 配色预设的存储 key
  static const String presetKey = 'focus_flow.theme_preset';

  /// 自定义主色的存储 key（存 ARGB 整数）
  static const String customColorKey = 'focus_flow.theme_custom_color';

  /// 是否正在使用自定义主色
  static const String useCustomKey = 'focus_flow.theme_use_custom';

  ThemeMode _mode;
  ThemePreset _preset;
  Color? _customColor;
  bool _useCustom;

  ThemeMode get mode => _mode;

  ThemePreset get preset => _preset;

  /// 用户自选的颜色（没选过为 null）
  Color? get customColor => _customColor;

  /// 当前是否使用自定义颜色
  bool get useCustom => _useCustom;

  bool get isDark => _mode == ThemeMode.dark;

  /// 当前实际使用的主色种子
  Color get seedColor {
    if (_useCustom) {
      final Color? custom = _customColor;
      if (custom != null) {
        return custom;
      }
    }
    return _preset.seed;
  }

  /// 启动时读取上次的选择；读取失败时保持默认。
  Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? savedMode = prefs.getString(prefsKey);
      if (savedMode != null) {
        for (final ThemeMode mode in ThemeMode.values) {
          if (mode.name == savedMode) {
            _mode = mode;
            break;
          }
        }
      }
      _preset = ThemePreset.fromStorage(prefs.getString(presetKey));
      final int? savedColor = prefs.getInt(customColorKey);
      if (savedColor != null) {
        _customColor = Color(savedColor);
      }
      // 自定义标记只有在颜色存在时才认，避免出现「勾了自定义但没有颜色」
      _useCustom = prefs.getBool(useCustomKey) == true && _customColor != null;
      notifyListeners();
    } catch (_) {
      // 本地存储不可用时保持默认主题即可，不影响启动
    }
  }

  void setMode(ThemeMode mode) {
    if (_mode == mode) {
      return;
    }
    _mode = mode;
    notifyListeners();
    _persist(<String, Object>{prefsKey: mode.name});
  }

  /// 切换配色预设（会退出自定义颜色）
  void setPreset(ThemePreset preset) {
    if (_preset == preset && !_useCustom) {
      return;
    }
    _preset = preset;
    _useCustom = false;
    notifyListeners();
    _persist(<String, Object>{
      presetKey: preset.storageValue,
      useCustomKey: false,
    });
  }

  /// 选择自定义主色
  void setCustomColor(Color color) {
    if (_useCustom && _customColor == color) {
      return;
    }
    _customColor = color;
    _useCustom = true;
    notifyListeners();
    _persist(<String, Object>{
      customColorKey: color.toARGB32(),
      useCustomKey: true,
    });
  }

  /// 在当前实际亮度上取反，用于主题切换按钮。
  void toggle(Brightness current) {
    setMode(current == Brightness.dark ? ThemeMode.light : ThemeMode.dark);
  }

  Future<void> _persist(Map<String, Object> values) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      for (final MapEntry<String, Object> entry in values.entries) {
        final Object value = entry.value;
        if (value is String) {
          await prefs.setString(entry.key, value);
        } else if (value is bool) {
          await prefs.setBool(entry.key, value);
        } else if (value is int) {
          await prefs.setInt(entry.key, value);
        }
      }
    } catch (_) {
      // 写入失败不阻断交互
    }
  }
}
