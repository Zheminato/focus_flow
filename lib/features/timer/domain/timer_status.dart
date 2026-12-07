/// 计时器的运行状态。
///
/// 状态转换（唯一合法路径）：
///
/// ```text
/// idle ──start──▶ running ──pause──▶ paused
///   ▲               │  ▲                │
///   │               │  └────resume──────┘
///   │               │
///   │             finish / 倒计时归零
///   │               ▼
///   └──reset──── finished
/// ```
///
/// - `idle`：未开始，显示初始值；
/// - `running`：正在走字；
/// - `paused`：暂停，累计秒数已凝固；
/// - `finished`：本次结束（自然结束或用户主动结束），等待重置或再来一轮。
enum TimerStatus {
  idle('idle'),
  running('running'),
  paused('paused'),
  finished('finished');

  const TimerStatus(this.storageValue);

  final String storageValue;

  static TimerStatus? fromStorage(String? value) {
    for (final TimerStatus status in TimerStatus.values) {
      if (status.storageValue == value) {
        return status;
      }
    }
    return null;
  }

  /// 是否处于「已经开始、还没结束」的进行中状态
  bool get isActive => this == TimerStatus.running || this == TimerStatus.paused;
}
