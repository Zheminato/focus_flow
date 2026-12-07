/// 计时器的三种模式。
///
/// 三种模式共用同一个 [TimerController]，同一时刻只有一个活动计时，
/// 不允许各自维护一条独立的定时器（否则会出现两个计时同时跑、时间互相覆盖）。
enum TimerMode {
  /// 正计时：从 0 往上累计，记录真实投入了多久
  stopwatch('stopwatch'),

  /// 倒计时：设定一个目标时长，到点结束
  countdown('countdown'),

  /// 番茄钟：工作 / 短休息 / 长休息循环
  pomodoro('pomodoro');

  const TimerMode(this.storageValue);

  /// 本地存储用的字符串，改动会影响老版本保存的状态，不要随意改
  final String storageValue;

  /// 从存储值还原，非法值返回 null（由调用方决定回退到哪里）
  static TimerMode? fromStorage(String? value) {
    for (final TimerMode mode in TimerMode.values) {
      if (mode.storageValue == value) {
        return mode;
      }
    }
    return null;
  }
}
