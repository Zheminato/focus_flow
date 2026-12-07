import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../data/backup/backup_format.dart';
import '../../data/database/preview_preferences_store.dart';
import '../../features/reminders/r2/reminder_defaults.dart';
import 'app_state.dart';
import '../r2_preview_profile.dart';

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
  static const String focusGoalKey = 'focusGoalMinutes';
  static const String defaultReminderKey = 'defaultScheduledReminderMinutes';

  /// Manual preview backups can carry portable business settings, unlike
  /// appearance-only WebDAV sync. Never export a hotkey, tray state or account.
  static Future<Map<String, Object?>> captureManualBackup({
    int? liveFocusGoalMinutes,
  }) async {
    final appearance = await capture();
    if (!hasWindowsR2) return appearance;
    final prefs = await SharedPreferences.getInstance();
    final goal =
        liveFocusGoalMinutes ?? prefs.getInt(AppState.focusGoalPrefsKey);
    return {
      ...appearance,
      if (goal != null &&
          goal >= AppState.minFocusGoalMinutes &&
          goal <= AppState.maxFocusGoalMinutes)
        focusGoalKey: goal,
      defaultReminderKey: await R2ReminderDefaults.read(),
    };
  }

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

  /// Validate portable settings before the local overwrite prompt.
  static void validateManualRestore(Map<String, Object?> data) {
    if (data.containsKey(focusGoalKey)) {
      final goal = data[focusGoalKey];
      if (goal is! int ||
          goal < AppState.minFocusGoalMinutes ||
          goal > AppState.maxFocusGoalMinutes) {
        throw const BackupException(
          BackupProblem.corrupt,
          'invalid focus goal',
        );
      }
    }
    if (data.containsKey(defaultReminderKey)) {
      final value = data[defaultReminderKey];
      if (value != null &&
          (value is! int || !R2ReminderDefaults.valid(value))) {
        throw const BackupException(
          BackupProblem.corrupt,
          'invalid default reminder',
        );
      }
    }
  }

  /// Store only the explicit appearance allowlist, never WebDAV configuration.
  static Future<void> writeInPreviewRestore(
    Transaction transaction,
    Map<String, Object?> data,
  ) async {
    for (final (key, value) in _restoreEntries(data)) {
      await PreviewPreferencesStore.writeIn(transaction, 'flutter.$key', value);
    }
    if (data.containsKey(focusGoalKey)) {
      final value = data[focusGoalKey];
      if (value is! int ||
          value < AppState.minFocusGoalMinutes ||
          value > AppState.maxFocusGoalMinutes) {
        throw const FormatException('Invalid backed-up focus goal');
      }
      await PreviewPreferencesStore.writeIn(
        transaction,
        'flutter.${AppState.focusGoalPrefsKey}',
        value,
      );
    }
    if (data.containsKey(defaultReminderKey)) {
      final value = data[defaultReminderKey];
      final key = 'flutter.${R2ReminderDefaults.key}';
      if (value == null) {
        await PreviewPreferencesStore.removeIn(transaction, key);
      } else if (value is int && R2ReminderDefaults.valid(value)) {
        await PreviewPreferencesStore.writeIn(transaction, key, value);
      } else {
        throw const FormatException('Invalid backed-up default reminder');
      }
    }
  }

  /// The Windows preview restores appearance in the business transaction.
  /// Refresh the plugin cache before reloading the theme and copy controllers.
  static Future<void> finishRestore(Map<String, Object?> data) async {
    if (hasWindowsR2) {
      await (await SharedPreferences.getInstance()).reload();
    } else {
      await apply(data);
    }
  }

  static Iterable<(String, Object)> _restoreEntries(
    Map<String, Object?> data,
  ) sync* {
    if (data[copyStyleKey] case final String value) {
      yield (CopyController.prefsKey, value);
    }
    if (data[themeModeKey] case final String value) {
      yield (ThemeController.prefsKey, value);
    }
    if (data[themePresetKey] case final String value) {
      yield (ThemeController.presetKey, value);
    }
    if (data[themeCustomColorKey] case final int value) {
      yield (ThemeController.customColorKey, value);
    }
    if (data[themeUseCustomKey] case final bool value) {
      yield (ThemeController.useCustomKey, value);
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
      for (final (key, value) in _restoreEntries(data)) {
        final ok = switch (value) {
          String() => await prefs.setString(key, value),
          int() => await prefs.setInt(key, value),
          bool() => await prefs.setBool(key, value),
          _ => false,
        };
        if (!ok) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}
