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
}
