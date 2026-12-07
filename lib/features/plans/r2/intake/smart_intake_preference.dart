import 'package:shared_preferences/shared_preferences.dart';

/// The setting controls the initial mode of a new editor. Existing drafts keep
/// their explicit mode and edits; manual entry is always available.
abstract final class R2SmartIntakePreference {
  static const key = 'r2.default_smart_intake';

  static Future<bool> read() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(key) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<bool> write(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setBool(key, value);
      if (!saved) await prefs.reload();
      return saved;
    } catch (_) {
      return false;
    }
  }
}
