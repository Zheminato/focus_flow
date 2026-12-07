import 'package:focus_flow/shared/utils/clock.dart';

/// 可手动推进的假时钟。
///
/// 计时测试不真的等 25 分钟：把时间「拨」到该到的位置，
/// 验证的是基于时间戳的计算是否正确。
class FakeClock implements Clock {
  FakeClock([DateTime? start])
      : _now = start ?? DateTime(2026, 12, 1, 9);

  DateTime _now;

  @override
  DateTime now() => _now;

  /// 把时间往后拨
  void advance(Duration duration) {
    _now = _now.add(duration);
  }

  /// 直接设置到某个时刻（用于模拟系统时间被改动）
  void jumpTo(DateTime time) {
    _now = time;
  }
}
