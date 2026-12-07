import 'package:material_ui/material_ui.dart';

/// 日期 / 时长的中文展示工具。
///
/// 项目暂不引入 intl 依赖，这里用最朴素的方式拼装文案，
/// 后续需要多语言时再替换为 intl。
class DateLabels {
  const DateLabels._();

  static const List<String> _weekdays = <String>['一', '二', '三', '四', '五', '六', '日'];

  /// 星期一 / 星期二 …
  static String weekday(DateTime date) => '星期${_weekdays[date.weekday - 1]}';

  /// 一 / 二 / 三 …
  static String weekdayShort(DateTime date) => _weekdays[date.weekday - 1];

  /// 2026年12月
  static String monthTitle(DateTime date) => '${date.year}年${date.month}月';

  /// 12月1日
  static String monthDay(DateTime date) => '${date.month}月${date.day}日';

  /// 12月1日 · 星期二
  static String monthDayWithWeekday(DateTime date) =>
      '${date.month}月${date.day}日 · ${weekday(date)}';

  /// 09:30
  static String time(DateTime date) =>
      '${_twoDigits(date.hour)}:${_twoDigits(date.minute)}';

  /// 把秒数格式化成 25:00
  static String clock(int totalSeconds) {
    final int safe = totalSeconds < 0 ? 0 : totalSeconds;
    return '${_twoDigits(safe ~/ 60)}:${_twoDigits(safe % 60)}';
  }

  /// 计时器大字显示：不足 1 小时用 MM:SS，超过 1 小时用 HH:MM:SS
  ///
  /// 正计时可能连续跑很久，只显示分钟会出现 125:30 这种难以阅读的数字。
  static String timerClock(int totalSeconds) {
    final int safe = totalSeconds < 0 ? 0 : totalSeconds;
    if (safe < 3600) {
      return clock(safe);
    }
    final int hours = safe ~/ 3600;
    final int minutes = (safe % 3600) ~/ 60;
    final int seconds = safe % 60;
    return '${_twoDigits(hours)}:${_twoDigits(minutes)}:${_twoDigits(seconds)}';
  }

  /// 今天 / 昨天 / 明天 / 12月29日
  static String relativeDay(DateTime target, DateTime today) {
    final int diff =
        DateUtils.dateOnly(target).difference(DateUtils.dateOnly(today)).inDays;
    return switch (diff) {
      0 => '今天',
      -1 => '昨天',
      1 => '明天',
      _ => monthDay(target),
    };
  }

  /// 今天 09:30
  static String relativeTime(DateTime target, DateTime today) =>
      '${relativeDay(target, today)} ${time(target)}';

  /// 1 小时 25 分 / 45 分钟
  static String duration(int minutes) {
    if (minutes <= 0) {
      return '0 分钟';
    }
    if (minutes < 60) {
      return '$minutes 分钟';
    }
    final int hours = minutes ~/ 60;
    final int rest = minutes % 60;
    return rest == 0 ? '$hours 小时' : '$hours 小时 $rest 分';
  }

  /// 统计卡片上的数值：85 分钟 → "85"，530 分钟 → "8.8"
  static String compactValue(int minutes) {
    if (minutes < 120) {
      return '$minutes';
    }
    final double hours = minutes / 60;
    return hours == hours.roundToDouble()
        ? hours.toStringAsFixed(0)
        : hours.toStringAsFixed(1);
  }

  /// 与 [compactValue] 搭配的单位
  static String compactUnit(int minutes) => minutes < 120 ? '分钟' : '小时';

  /// 百分比文案
  static String percent(double value) => '${(value * 100).round()}%';

  /// 本周周一
  static DateTime weekStart(DateTime date) {
    final DateTime day = DateUtils.dateOnly(date);
    return day.subtract(Duration(days: day.weekday - 1));
  }

  static String _twoDigits(int value) =>
      value < 10 ? '0$value' : value.toString();
}
