import '../../shared/models/plan_series.dart';

/// 重复系列数据访问接口。
///
/// 系列只存规则；每一期是 `plans` 里的一行。例外（被删掉 / 被单独改过的
/// 槽位）单独记一张表，避免「下一次生成又把删掉的那期插回来」。
abstract interface class PlanSeriesRepository {
  List<PlanSeries> readAll();

  PlanSeries? findById(String id);

  void insert(PlanSeries series);

  void update(PlanSeries series);

  /// 删除系列本身（不动已生成的实例，调用方决定历史怎么处理）
  bool delete(String id);

  /// 某个系列的例外槽位
  Set<String> skippedKeys(String seriesId);

  /// 标记一个槽位「不要再生成了」
  void markSkipped(String seriesId, String occurrenceKey);

  /// 取消跳过标记（恢复某一期时用）
  void clearSkipped(String seriesId, String occurrenceKey);
}

/// 内存实现（测试与演示用）。
class InMemoryPlanSeriesRepository implements PlanSeriesRepository {
  InMemoryPlanSeriesRepository({
    List<PlanSeries> series = const <PlanSeries>[],
    Map<String, Set<String>> skipped = const <String, Set<String>>{},
  }) : _series = List<PlanSeries>.of(series),
       _skipped = <String, Set<String>>{
         for (final MapEntry<String, Set<String>> e in skipped.entries)
           e.key: Set<String>.of(e.value),
       };

  final List<PlanSeries> _series;
  final Map<String, Set<String>> _skipped;

  @override
  List<PlanSeries> readAll() => List<PlanSeries>.unmodifiable(_series);

  @override
  PlanSeries? findById(String id) {
    for (final PlanSeries item in _series) {
      if (item.id == id) {
        return item;
      }
    }
    return null;
  }

  @override
  void insert(PlanSeries series) {
    _series.add(series);
  }

  @override
  void update(PlanSeries series) {
    final int index = _series.indexWhere((PlanSeries item) => item.id == series.id);
    if (index != -1) {
      _series[index] = series;
    }
  }

  @override
  bool delete(String id) {
    final int index = _series.indexWhere((PlanSeries item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _series.removeAt(index);
    _skipped.remove(id);
    return true;
  }

  @override
  Set<String> skippedKeys(String seriesId) =>
      Set<String>.unmodifiable(_skipped[seriesId] ?? const <String>{});

  @override
  void markSkipped(String seriesId, String occurrenceKey) {
    _skipped.putIfAbsent(seriesId, () => <String>{}).add(occurrenceKey);
  }

  @override
  void clearSkipped(String seriesId, String occurrenceKey) {
    _skipped[seriesId]?.remove(occurrenceKey);
  }
}
