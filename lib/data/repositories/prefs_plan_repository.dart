import '../../shared/models/plan_entry.dart';
import '../storage/json_store.dart';
import 'plan_repository.dart';

/// [PlanRepository] 的本地持久化实现。
///
/// 与待办同样的策略：启动时整份读入内存，增删改时异步落盘并串行排队。
class PrefsPlanRepository implements PlanRepository {
  PrefsPlanRepository._(this._store, this._plans);

  /// 从本地存储装配。
  ///
  /// [seed] 只在「本地还没有这份数据」时调用一次，用于首次安装写入演示计划。
  static Future<PrefsPlanRepository> load({
    required List<PlanEntry> Function() seed,
    JsonListStore<PlanEntry>? store,
  }) async {
    final JsonListStore<PlanEntry> effective =
        store ??
        JsonListStore<PlanEntry>(
          key: StorageKeys.plans,
          toJson: _encode,
          fromJson: PlanEntry.fromJson,
        );
    final List<PlanEntry>? loaded = await effective.read();
    if (loaded != null) {
      return PrefsPlanRepository._(effective, List<PlanEntry>.of(loaded));
    }
    final List<PlanEntry> seeded = seed();
    effective.write(seeded);
    return PrefsPlanRepository._(effective, List<PlanEntry>.of(seeded));
  }

  final JsonListStore<PlanEntry> _store;
  final List<PlanEntry> _plans;

  static Map<String, Object?> _encode(PlanEntry value) => value.toJson();

  @override
  List<PlanEntry> readAll() => List<PlanEntry>.unmodifiable(_plans);

  @override
  PlanEntry? findById(String id) {
    for (final PlanEntry plan in _plans) {
      if (plan.id == id) {
        return plan;
      }
    }
    return null;
  }

  @override
  void insert(PlanEntry plan) {
    _plans.add(plan);
    _store.write(_plans);
  }

  @override
  bool insertIfAbsent(PlanEntry plan) {
    for (final PlanEntry existing in _plans) {
      if (existing.id == plan.id) {
        return false;
      }
      if (plan.seriesId != null &&
          existing.seriesId == plan.seriesId &&
          existing.occurrenceKey == plan.occurrenceKey) {
        return false;
      }
    }
    insert(plan);
    return true;
  }

  @override
  void update(PlanEntry plan) {
    final int index = _plans.indexWhere((PlanEntry item) => item.id == plan.id);
    if (index == -1) {
      return;
    }
    _plans[index] = plan;
    _store.write(_plans);
  }

  @override
  bool delete(String id) {
    final int index = _plans.indexWhere((PlanEntry item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _plans.removeAt(index);
    _store.write(_plans);
    return true;
  }

  @override
  int deleteSeriesOccurrences(String seriesId, {DateTime? from}) {
    final List<PlanEntry> doomed = _plans.where((PlanEntry plan) {
      if (plan.seriesId != seriesId) {
        return false;
      }
      if (from == null) {
        return true;
      }
      return !plan.at.isBefore(from);
    }).toList();
    for (final PlanEntry plan in doomed) {
      _plans.remove(plan);
    }
    if (doomed.isNotEmpty) {
      _store.write(_plans);
    }
    return doomed.length;
  }

  @override
  List<PlanEntry> bySeries(String seriesId) => List<PlanEntry>.unmodifiable(
    _plans.where((PlanEntry plan) => plan.seriesId == seriesId),
  );

  /// 等待写入落地（测试与退出前使用）
  Future<void> flush() => _store.flush();
}
