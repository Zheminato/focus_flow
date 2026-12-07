import '../../shared/models/timer_group.dart';
import '../storage/json_store.dart';
import 'timer_group_repository.dart';

/// [TimerGroupRepository] 的本地持久化实现。
class PrefsTimerGroupRepository implements TimerGroupRepository {
  PrefsTimerGroupRepository._(this._store, this._groups);

  /// 从本地存储装配；[seed] 只在「还没有数据」时执行一次。
  static Future<PrefsTimerGroupRepository> load({
    required List<TimerGroup> Function() seed,
    JsonListStore<TimerGroup>? store,
  }) async {
    final JsonListStore<TimerGroup> effective =
        store ??
        JsonListStore<TimerGroup>(
          key: StorageKeys.taskGroups,
          toJson: _encode,
          fromJson: TimerGroup.fromJson,
        );
    final List<TimerGroup>? loaded = await effective.read();
    if (loaded != null) {
      return PrefsTimerGroupRepository._(
        effective,
        List<TimerGroup>.of(loaded),
      );
    }
    final List<TimerGroup> seeded = seed();
    effective.write(seeded);
    return PrefsTimerGroupRepository._(
      effective,
      List<TimerGroup>.of(seeded),
    );
  }

  final JsonListStore<TimerGroup> _store;
  final List<TimerGroup> _groups;

  static Map<String, Object?> _encode(TimerGroup value) => value.toJson();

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
  void insert(TimerGroup group) {
    _groups.add(group);
    _store.write(_groups);
  }

  @override
  void update(TimerGroup group) {
    final int index = _groups.indexWhere(
      (TimerGroup item) => item.id == group.id,
    );
    if (index == -1) {
      return;
    }
    _groups[index] = group;
    _store.write(_groups);
  }

  @override
  bool delete(String id) {
    final int index = _groups.indexWhere((TimerGroup item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _groups.removeAt(index);
    _store.write(_groups);
    return true;
  }

  Future<void> flush() => _store.flush();
}
