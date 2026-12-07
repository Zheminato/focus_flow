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

  /// 更新一条计划（按 id 覆盖）
  void update(PlanEntry plan);

  /// 删除一条计划，返回是否真的删掉了
  bool delete(String id);
}
