import '../../shared/models/inbox_note.dart';

/// 收集箱数据访问接口。
///
/// 与 [TaskRepository] 一样，只负责存取，不负责业务判断。
abstract interface class NoteRepository {
  /// 全部记录（顺序不做保证，排序交给调用方）
  List<InboxNote> readAll();

  /// 按 id 查找，不存在时返回 null
  InboxNote? findById(String id);

  /// 新增一条记录
  void insert(InboxNote note);

  /// 更新一条记录（按 id 覆盖，V0.4.0 收集箱支持改内容后新增）
  void update(InboxNote note);

  /// 删除一条记录，返回是否真的删掉了
  bool delete(String id);
}
