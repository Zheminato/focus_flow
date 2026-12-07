import '../../shared/models/timer_group.dart';

/// 计时集数据访问接口。
///
/// 与其它仓储一样只负责存取；「成员是否还存在」由 AppState 过滤。
abstract interface class TimerGroupRepository {
  /// 全部计时集（顺序不做保证，排序交给调用方）
  List<TimerGroup> readAll();

  /// 按 id 查找，不存在时返回 null
  TimerGroup? findById(String id);

  void insert(TimerGroup group);

  void update(TimerGroup group);

  /// 删除，返回是否真的删掉了
  bool delete(String id);
}
