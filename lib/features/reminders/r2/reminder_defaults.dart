import 'package:shared_preferences/shared_preferences.dart';

/// An opt-in default is an advance on the scheduled time, not a deadline.
abstract final class R2ReminderDefaults {
  static const key = 'r2.default_scheduled_reminder_minutes';

  static bool valid(int minutes) => minutes >= 0 && minutes <= 525600;

  static Future<int?> read() async {
    try {
      final value = (await SharedPreferences.getInstance()).getInt(key);
      return value != null && valid(value) ? value : null;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> write(int? minutes) async {
    if (minutes != null && !valid(minutes)) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = minutes == null
          ? await prefs.remove(key)
          : await prefs.setInt(key, minutes);
      if (!saved) await prefs.reload();
      return saved;
    } catch (_) {
      return false;
    }
  }
}
