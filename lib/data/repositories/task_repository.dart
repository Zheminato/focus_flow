import '../../shared/models/task_item.dart';

/// 待办数据访问接口。
///
/// 存在的意义是把「数据从哪来」和「业务怎么用」分开：
/// - 页面只认识 [AppState]；
/// - [AppState] 只认识本接口；
/// - V0.3.0 用内存实现（`in_memory_task_repository.dart`），
///   V0.4.0 接入 SQLite 时新增一个实现即可，页面与 AppState 都不需要改。
///
/// 约定：
/// - 返回值一律是不可变快照，调用方修改不会影响仓储内部数据；
/// - 仓储只负责存取，不负责校验、排序和拼装展示字段。
abstract interface class TaskRepository {
  /// 全部待办（顺序不做保证，排序交给调用方）
  List<TaskItem> readAll();

  /// 按 id 查找，不存在时返回 null
  TaskItem? findById(String id);

  /// 新增一条待办
  void insert(TaskItem task);

  /// 更新一条待办（按 id 覆盖）
  void update(TaskItem task);

  /// 删除一条待办，返回是否真的删掉了
  bool delete(String id);
}
