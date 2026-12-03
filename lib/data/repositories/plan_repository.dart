import '../../shared/models/plan_entry.dart';

/// 计划数据访问接口。
///
/// 与 `TaskRepository` 一样只负责存取，不负责排序与校验。
abstract interface class PlanRepository {
  /// 全部计划（顺序不做保证，排序交给调用方）
  List<PlanEntry> readAll();

  /// 按 id 查找，不存在时返回 null
  PlanEntry? findById(String id);

  /// 新增一条计划
  void insert(PlanEntry plan);

  /// 新增一条计划，但同一个系列的同一个槽位已经存在时跳过。
  ///
  /// 返回是否真的插进去了。重复计划每次进日历都会调一次，
  /// 返回值让调用方知道「这一期是新的还是本来就有」。
  bool insertIfAbsent(PlanEntry plan);

  /// 更新一条计划（按 id 覆盖）
  void update(PlanEntry plan);

  /// 删除一条计划，返回是否真的删掉了
  bool delete(String id);

  /// 删除某个系列在某天之后（含）的所有实例，返回删除条数
  int deleteSeriesOccurrences(String seriesId, {DateTime? from});

  /// 某个系列的全部实例
  List<PlanEntry> bySeries(String seriesId);
}
