import '../../shared/models/focus_session.dart';

/// 专注记录的数据访问接口。
///
/// 与其它仓储不同，这里没有 `update`：一条专注记录结算之后就应该是不可变的，
/// 只能新增。`insert` 必须做到**幂等**——同一段专注重复结算也只留一条，
/// 这是「不重复生成历史」的底层保障。
abstract interface class FocusSessionRepository {
  /// 全部记录（顺序不做保证，展示层自己排序）
  List<FocusSession> readAll();

  /// 新增一条记录；id 已存在时忽略，不覆盖、不重复
  void insert(FocusSession session);

  /// 某个 id 是否已经存在
  bool exists(String id);
}
