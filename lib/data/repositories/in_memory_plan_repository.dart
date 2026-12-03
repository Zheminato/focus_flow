import '../../shared/models/plan_entry.dart';
import 'plan_repository.dart';

/// [PlanRepository] 的内存实现，用于演示与测试。
class InMemoryPlanRepository implements PlanRepository {
  InMemoryPlanRepository([List<PlanEntry> seed = const <PlanEntry>[]])
    : _plans = List<PlanEntry>.of(seed);

  final List<PlanEntry> _plans;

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
    _plans.add(plan);
    return true;
  }

  @override
  void update(PlanEntry plan) {
    final int index = _plans.indexWhere((PlanEntry item) => item.id == plan.id);
    if (index == -1) {
      return;
    }
    _plans[index] = plan;
  }

  @override
  bool delete(String id) {
    final int index = _plans.indexWhere((PlanEntry item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _plans.removeAt(index);
    return true;
  }

  @override
  int deleteSeriesOccurrences(String seriesId, {DateTime? from}) {
    final DateTime? boundary = from;
    final List<PlanEntry> doomed = _plans.where((PlanEntry plan) {
      if (plan.seriesId != seriesId) {
        return false;
      }
      if (boundary == null) {
        return true;
      }
      return !plan.at.isBefore(boundary);
    }).toList();
    for (final PlanEntry plan in doomed) {
      _plans.remove(plan);
    }
    return doomed.length;
  }

  @override
  List<PlanEntry> bySeries(String seriesId) => List<PlanEntry>.unmodifiable(
    _plans.where((PlanEntry plan) => plan.seriesId == seriesId),
  );
}
