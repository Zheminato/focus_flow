import 'package:material_ui/material_ui.dart';

import '../utils/date_labels.dart';

/// 四象限的观察范围：只看今天、看本周、看本月。
///
/// 抽成枚举而不是给页面传两个 `DateTime`，是因为「范围」不只是两个边界：
/// - 边界要由同一个锚点（今天）推出来，页面不该各自算一遍；
/// - 周起点、月起点这类口径必须只有一处实现，否则「这周」在页面和
///   测试里会算成两个不同的区间；
/// - 范围标题、空状态文案都要按它分支。
///
/// 全部按**本地日期**计算，不碰 UTC：东八区凌晨 0~8 点用 UTC 判断会把
/// 「今天」算成昨天。[DateTime] 的构造参数也都是本地时间。
enum QuadrantRange {
  /// 只看今天
  day,

  /// 本周（周一 ~ 周日）
  week,

  /// 本月（自然月，1 号到月末）
  month;

  /// 范围起点（含）。今天的 0 点 / 本周一 0 点 / 本月 1 号 0 点。
  DateTime startOf(DateTime anchor) {
    final DateTime day = DateUtils.dateOnly(anchor);
    return switch (this) {
      QuadrantRange.day => day,
      QuadrantRange.week => DateLabels.weekStart(day),
      QuadrantRange.month => DateTime(day.year, day.month),
    };
  }

  /// 范围终点（**不含**）。
  ///
  /// 用 `DateTime(y, m, d + n)` 而不是 `add(Duration(days: n))`：
  /// 后者是加 24 小时的绝对时长，遇上夏令时切换会偏一小时；
  /// 前者按日历日推进，永远是下一天的 0 点。
  DateTime endOf(DateTime anchor) {
    final DateTime start = startOf(anchor);
    return switch (this) {
      QuadrantRange.day => DateTime(start.year, start.month, start.day + 1),
      QuadrantRange.week => DateTime(start.year, start.month, start.day + 7),
      QuadrantRange.month => DateTime(start.year, start.month + 1),
    };
  }

  /// 某个时刻是否落在本范围内（左闭右开）
  bool contains(DateTime moment, DateTime anchor) {
    return !moment.isBefore(startOf(anchor)) && moment.isBefore(endOf(anchor));
  }
}
