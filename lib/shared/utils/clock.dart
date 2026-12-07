/// 时间来源抽象。
///
/// 计时器的时间计算必须依赖「当前时间戳」，而不是「ticker 触发了几次」：
/// - 切到后台时 Dart 的执行会被系统暂停，`Timer.periodic` 不再准点；
/// - 进程被回收后重新启动，只有时间戳能算出真正过去了多久。
///
/// 把「取当前时间」抽出来后，测试可以注入假时钟，不用真的等 25 分钟。
abstract interface class Clock {
  /// 当前时间
  DateTime now();
}

/// 跟随系统时间的实现（生产环境使用）。
///
/// 注意：系统时间被用户手动改动时，计算结果会随之跳变，
/// [TimerController] 对负的时间差做了保护，不会出现倒着走的情况。
class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now();
}
