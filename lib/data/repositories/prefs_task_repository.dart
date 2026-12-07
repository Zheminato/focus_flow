import '../../shared/models/task_item.dart';
import '../storage/json_store.dart';
import 'task_repository.dart';

/// [TaskRepository] 的本地持久化实现。
///
/// 接口保持同步（页面与 `AppState` 不用改），内部做法是：
/// - 启动时一次性把整个列表读进内存，之后读操作都走内存；
/// - 每次增删改都触发一次异步落盘，连续操作按顺序排队，不会互相覆盖。
class PrefsTaskRepository implements TaskRepository {
  PrefsTaskRepository._(this._store, this._tasks);

  /// 从本地存储装配。
  ///
  /// [seed] 只在「本地还没有这份数据」时调用一次，用于首次安装写入演示数据。
  /// 之后即使数据被清空成空列表，也不会再重新插入，避免出现「删了又长回来」。
  static Future<PrefsTaskRepository> load({
    required List<TaskItem> Function() seed,
    JsonListStore<TaskItem>? store,
  }) async {
    final JsonListStore<TaskItem> effective =
        store ??
        JsonListStore<TaskItem>(
          key: StorageKeys.tasks,
          toJson: _encode,
          fromJson: TaskItem.fromJson,
        );
    final List<TaskItem>? loaded = await effective.read();
    if (loaded != null) {
      return PrefsTaskRepository._(effective, List<TaskItem>.of(loaded));
    }
    final List<TaskItem> seeded = seed();
    effective.write(seeded);
    return PrefsTaskRepository._(effective, List<TaskItem>.of(seeded));
  }

  final JsonListStore<TaskItem> _store;
  final List<TaskItem> _tasks;

  static Map<String, Object?> _encode(TaskItem value) => value.toJson();

  @override
  List<TaskItem> readAll() => List<TaskItem>.unmodifiable(_tasks);

  @override
  TaskItem? findById(String id) {
    for (final TaskItem task in _tasks) {
      if (task.id == id) {
        return task;
      }
    }
    return null;
  }

  @override
  void insert(TaskItem task) {
    _tasks.add(task);
    _store.write(_tasks);
  }

  @override
  void update(TaskItem task) {
    final int index = _tasks.indexWhere((TaskItem item) => item.id == task.id);
    if (index == -1) {
      return;
    }
    _tasks[index] = task;
    _store.write(_tasks);
  }

  @override
  bool delete(String id) {
    final int index = _tasks.indexWhere((TaskItem item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _tasks.removeAt(index);
    _store.write(_tasks);
    return true;
  }

  /// 等待写入落地（测试与退出前使用）
  Future<void> flush() => _store.flush();
}
