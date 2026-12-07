import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The portable preview never installs a service or enables startup by default.
enum PreviewLoginStartupState { disabled, enabled, conflict, unavailable }

/// Login startup is managed by Windows, not restored from portable preferences.
abstract final class DesktopWindowLifecycle {
  static const _channel = MethodChannel('focus_flow/windows_lifecycle');
  static const storageKey = 'r2.windows.close_to_tray';

  static Future<PreviewLoginStartupState> loginStartupStatus() =>
      _loginStartup('previewLoginStartupStatus');

  static Future<PreviewLoginStartupState> saveLoginStartup(bool enabled) =>
      _loginStartup('configurePreviewLoginStartup', enabled);

  static Future<PreviewLoginStartupState> _loginStartup(
    String method, [
    bool? enabled,
  ]) async {
    try {
      final state = await _channel.invokeMethod<String>(method, enabled);
      return switch (state) {
        'disabled' => PreviewLoginStartupState.disabled,
        'enabled' => PreviewLoginStartupState.enabled,
        'conflict' => PreviewLoginStartupState.conflict,
        _ => PreviewLoginStartupState.unavailable,
      };
    } on PlatformException {
      return PreviewLoginStartupState.unavailable;
    } on MissingPluginException {
      return PreviewLoginStartupState.unavailable;
    }
  }

  static Future<bool> closeToTrayEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(storageKey) ?? false;
  }

  static Future<bool> restore() async {
    try {
      return await _configure(await closeToTrayEnabled());
    } catch (_) {
      return false; // the native default remains normal exit
    }
  }

  static Future<bool> saveCloseToTray(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getBool(storageKey) ?? false;
    if (!await _configure(enabled)) return false;
    try {
      if (await prefs.setBool(storageKey, enabled)) return true;
    } catch (_) {
      // Restore the prior runtime preference if persistence failed.
    }
    await _configure(previous);
    try {
      await prefs.reload();
    } catch (_) {
      // Caller already receives a write-failure result.
    }
    return false;
  }

  static Future<bool> _configure(bool enabled) async {
    try {
      return (await _channel.invokeMethod<bool>(
            'configureCloseToTray',
            enabled,
          )) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
