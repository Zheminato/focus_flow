import 'dart:async';

/// 串行写盘队列。
///
/// SQLite 的写操作是异步的，而 V0.4.0 的仓储接口是同步的（页面与测试都依赖
/// 同步读取）。这里的做法是：
/// - 写操作先改内存镜像，页面立刻看到结果；
/// - 同时把落库任务排进这条队列，按顺序执行，后一次不会覆盖前一次；
/// - 单次写失败只影响那一条的持久化，不抛出到界面，也不会让队列卡死。
class WriteQueue {
  Future<void> _chain = Future<void>.value();

  /// 排入一个写入任务
  void add(Future<void> Function() task) {
    _chain = _chain.then((_) async {
      try {
        await task();
      } catch (_) {
        // 落盘失败不影响当前会话，最坏结果是下次启动读到旧数据
      }
    });
  }

  /// 等待已有写入全部完成（测试与退出前使用）
  /// Unlike [add], returns the write result and preserves its error for the
  /// caller, while keeping subsequent queued writes runnable.
  Future<T> submit<T>(Future<T> Function() task) {
    final operation = _chain.then((_) => task());
    _chain = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return operation;
  }

  Future<void> flush() => _chain;
}
