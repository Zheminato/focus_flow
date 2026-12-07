import '../../shared/models/timer_group.dart';
import 'timer_group_repository.dart';

/// [TimerGroupRepository] 的内存实现，用于演示与测试。
class InMemoryTimerGroupRepository implements TimerGroupRepository {
  InMemoryTimerGroupRepository([
    List<TimerGroup> seed = const <TimerGroup>[],
  ]) : _groups = List<TimerGroup>.of(seed);

  final List<TimerGroup> _groups;

  @override
  List<TimerGroup> readAll() => List<TimerGroup>.unmodifiable(_groups);

  @override
  TimerGroup? findById(String id) {
    for (final TimerGroup group in _groups) {
      if (group.id == id) {
        return group;
      }
    }
    return null;
  }

  @override
  void insert(TimerGroup group) => _groups.add(group);

  @override
  void update(TimerGroup group) {
    final int index = _groups.indexWhere(
      (TimerGroup item) => item.id == group.id,
    );
    if (index == -1) {
      return;
    }
    _groups[index] = group;
  }

  @override
  bool delete(String id) {
    final int index = _groups.indexWhere((TimerGroup item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _groups.removeAt(index);
    return true;
  }
}
