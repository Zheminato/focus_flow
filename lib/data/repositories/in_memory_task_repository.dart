import '../../shared/models/task_item.dart';
import 'task_repository.dart';

/// [TaskRepository] 的内存实现。
///
/// 数据只活在这个对象里，进程退出即消失，用于 V0.3.0 的演示与测试。
/// V0.4.0 接入 SQLite 时，新增 `SqliteTaskRepository` 并替换装配处即可。
class InMemoryTaskRepository implements TaskRepository {
  InMemoryTaskRepository([List<TaskItem> seed = const <TaskItem>[]])
    : _tasks = List<TaskItem>.of(seed);

  final List<TaskItem> _tasks;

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
  }

  @override
  void update(TaskItem task) {
    final int index = _tasks.indexWhere((TaskItem item) => item.id == task.id);
    if (index == -1) {
      return;
    }
    _tasks[index] = task;
  }

  @override
  bool delete(String id) {
    final int index = _tasks.indexWhere((TaskItem item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _tasks.removeAt(index);
    return true;
  }
}
