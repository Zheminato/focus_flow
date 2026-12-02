import 'package:shared_preferences/shared_preferences.dart';

import '../copy/copy_provider.dart';
import 'theme_controller.dart';

/// 外观偏好（文案风格、明暗模式、配色）的备份读写。
///
/// 为什么单独放一份：业务数据在 SQLite，外观偏好在 SharedPreferences，
/// 两边的事务互不相干。清除数据时只清业务数据（外观偏好原样保留），
/// 导入时才按备份覆盖这三项——所以要有一处地方明确「哪些 key 算外观偏好」。
///
/// 存成带语义的字段名而不是原始 key：备份文件是给人看的，
/// 也方便以后改 key 名而不破坏旧备份。
class AppearanceBackup {
  const AppearanceBackup._();

  static const String copyStyleKey = 'copyStyle';
  static const String themeModeKey = 'themeMode';
  static const String themePresetKey = 'themePreset';
  static const String themeCustomColorKey = 'themeCustomColor';
  static const String themeUseCustomKey = 'themeUseCustom';

  /// 读当前外观偏好；读不到就返回空表（备份照做，只是不带偏好）
  static Future<Map<String, Object?>> capture() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final Map<String, Object?> data = <String, Object?>{};
      final String? style = prefs.getString(CopyController.prefsKey);
      if (style != null) {
        data[copyStyleKey] = style;
      }
      final String? mode = prefs.getString(ThemeController.prefsKey);
      if (mode != null) {
        data[themeModeKey] = mode;
      }
      final String? preset = prefs.getString(ThemeController.presetKey);
      if (preset != null) {
        data[themePresetKey] = preset;
      }
      final int? color = prefs.getInt(ThemeController.customColorKey);
      if (color != null) {
        data[themeCustomColorKey] = color;
      }
      final bool? useCustom = prefs.getBool(ThemeController.useCustomKey);
      if (useCustom != null) {
        data[themeUseCustomKey] = useCustom;
      }
      return data;
    } catch (_) {
      return const <String, Object?>{};
    }
  }

  /// 把备份里的偏好写回本地。
  ///
  /// 只写备份里真实带的项：一次没有外观偏好的备份（比如手写的最小备份）
  /// 不应该把用户当前的主题抹掉。返回是否写入成功。
  static Future<bool> apply(Map<String, Object?> data) async {
    if (data.isEmpty) {
      return true;
    }
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final Object? style = data[copyStyleKey];
      if (style is String) {
        await prefs.setString(CopyController.prefsKey, style);
      }
      final Object? mode = data[themeModeKey];
      if (mode is String) {
        await prefs.setString(ThemeController.prefsKey, mode);
      }
      final Object? preset = data[themePresetKey];
      if (preset is String) {
        await prefs.setString(ThemeController.presetKey, preset);
      }
      final Object? color = data[themeCustomColorKey];
      if (color is int) {
        await prefs.setInt(ThemeController.customColorKey, color);
      }
      final Object? useCustom = data[themeUseCustomKey];
      if (useCustom is bool) {
        await prefs.setBool(ThemeController.useCustomKey, useCustom);
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}
