import '../../../shared/models/plan_entry.dart';

/// 计划列表的排序字段。
enum PlanSortField {
  /// 按创建时间
  createdAt('创建时间'),

  /// 按计划名称
  title('名称'),

  /// 按最近使用（没有使用记录时回落创建时间）
  lastUsed('最近使用');

  const PlanSortField(this.label);

  final String label;

  static PlanSortField fromName(String? name) {
    for (final PlanSortField field in PlanSortField.values) {
      if (field.name == name) {
        return field;
      }
    }
    return PlanSortField.createdAt;
  }
}

/// 计划的查询条件：搜索、标签筛选、排序、归档。
///
/// 四件事互相独立：换排序不影响筛选结果，换筛选也不重置排序。
/// 日历本身按日期排，不吃这里的排序；它吃的是搜索与标签筛选。
class PlanQuery {
  const PlanQuery({
    this.search = '',
    this.tagIds = const <String>{},
    this.untaggedOnly = false,
    this.sort = PlanSortField.createdAt,
    this.ascending = false,
    this.archived = false,
  });

  /// 名称关键字（去首尾空格、大小写不敏感）
  final String search;

  /// 选中的标签。多选时取**交集**（同时具备这些标签的计划）。
  final Set<String> tagIds;

  /// 只看没有标签的计划（与 [tagIds] 互斥，由调用方保证）
  final bool untaggedOnly;

  final PlanSortField sort;

  /// true = 正序（旧的 / A→Z / 最久没用），false = 倒序
  final bool ascending;

  /// 是否查询归档计划。普通列表与归档列表永远分开。
  final bool archived;

  bool get hasFilter =>
      search.trim().isNotEmpty || tagIds.isNotEmpty || untaggedOnly;

  PlanQuery copyWith({
    String? search,
    Set<String>? tagIds,
    bool? untaggedOnly,
    PlanSortField? sort,
    bool? ascending,
    bool? archived,
  }) {
    return PlanQuery(
      search: search ?? this.search,
      tagIds: tagIds ?? this.tagIds,
      untaggedOnly: untaggedOnly ?? this.untaggedOnly,
      sort: sort ?? this.sort,
      ascending: ascending ?? this.ascending,
      archived: archived ?? this.archived,
    );
  }

  /// 应用筛选与排序，返回新列表（不修改入参）。
  List<PlanEntry> apply(List<PlanEntry> plans) {
    final String needle = search.trim().toLowerCase();
    final List<PlanEntry> result = <PlanEntry>[];
    for (final PlanEntry plan in plans) {
      if (plan.archived != archived) {
        continue;
      }
      if (needle.isNotEmpty && !plan.title.toLowerCase().contains(needle)) {
        continue;
      }
      if (untaggedOnly) {
        if (plan.tagIds.isNotEmpty) {
          continue;
        }
      } else if (tagIds.isNotEmpty) {
        // 交集：计划必须同时具备所有选中的标签
        if (!tagIds.every(plan.tagIds.contains)) {
          continue;
        }
      }
      result.add(plan);
    }

    result.sort((PlanEntry a, PlanEntry b) {
      final int primary = _compare(a, b);
      if (primary != 0) {
        return ascending ? primary : -primary;
      }
      // 同值时按时刻兜底，保证顺序稳定
      return a.at.compareTo(b.at);
    });
    return List<PlanEntry>.unmodifiable(result);
  }

  int _compare(PlanEntry a, PlanEntry b) {
    switch (sort) {
      case PlanSortField.createdAt:
        return a.createdAt.compareTo(b.createdAt);
      case PlanSortField.title:
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      case PlanSortField.lastUsed:
        final DateTime aTime = a.lastUsedAt ?? a.createdAt;
        final DateTime bTime = b.lastUsedAt ?? b.createdAt;
        return aTime.compareTo(bTime);
    }
  }
}
