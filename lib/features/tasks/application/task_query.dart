import '../../../shared/models/task_item.dart';

/// 任务列表的排序字段。
enum TaskSortField {
  /// 按创建时间
  createdAt('创建时间'),

  /// 按任务名称
  title('名称'),

  /// 按最近使用（没有使用记录时回落创建时间）
  lastUsed('最近使用');

  const TaskSortField(this.label);

  final String label;

  static TaskSortField fromName(String? name) {
    for (final TaskSortField field in TaskSortField.values) {
      if (field.name == name) {
        return field;
      }
    }
    return TaskSortField.createdAt;
  }
}

/// 任务列表的查询条件。
///
/// 筛选（标签 / 未打标签）与搜索、排序三件事互相独立：
/// 换排序不影响筛选结果，换筛选也不重置排序。
class TaskQuery {
  const TaskQuery({
    this.search = '',
    this.tagIds = const <String>{},
    this.untaggedOnly = false,
    this.sort = TaskSortField.createdAt,
    this.ascending = false,
    this.archived = false,
  });

  /// 名称关键字（去首尾空格、大小写不敏感）
  final String search;

  /// 选中的标签。多选时取**交集**（同时具备这些标签的任务）。
  ///
  /// 交集比并集更符合「缩小范围」的直觉：先选「工作」，再选「重要」，
  /// 得到的应该是两者的交叉，而不是所有工作 + 所有重要。
  final Set<String> tagIds;

  /// 只看没有标签的任务（与 [tagIds] 互斥，由调用方保证）
  final bool untaggedOnly;

  final TaskSortField sort;

  /// true = 正序（旧的 / A→Z / 最久没用），false = 倒序
  final bool ascending;

  /// 是否查询归档任务。普通列表与归档列表永远分开。
  final bool archived;

  bool get hasFilter => search.trim().isNotEmpty || tagIds.isNotEmpty || untaggedOnly;

  TaskQuery copyWith({
    String? search,
    Set<String>? tagIds,
    bool? untaggedOnly,
    TaskSortField? sort,
    bool? ascending,
    bool? archived,
  }) {
    return TaskQuery(
      search: search ?? this.search,
      tagIds: tagIds ?? this.tagIds,
      untaggedOnly: untaggedOnly ?? this.untaggedOnly,
      sort: sort ?? this.sort,
      ascending: ascending ?? this.ascending,
      archived: archived ?? this.archived,
    );
  }

  /// 应用筛选与排序，返回新列表（不修改入参）。
  List<TaskItem> apply(List<TaskItem> tasks) {
    final String needle = search.trim().toLowerCase();
    final List<TaskItem> result = <TaskItem>[];
    for (final TaskItem task in tasks) {
      if (task.archived != archived) {
        continue;
      }
      if (needle.isNotEmpty && !task.title.toLowerCase().contains(needle)) {
        continue;
      }
      if (untaggedOnly) {
        if (task.tagIds.isNotEmpty) {
          continue;
        }
      } else if (tagIds.isNotEmpty) {
        // 交集：任务必须同时具备所有选中的标签
        if (!tagIds.every(task.tagIds.contains)) {
          continue;
        }
      }
      result.add(task);
    }

    result.sort((TaskItem a, TaskItem b) {
      final int primary = _compare(a, b);
      if (primary != 0) {
        return ascending ? primary : -primary;
      }
      // 同值时用创建时间兜底，保证顺序稳定、不会每次重建都跳来跳去
      return b.createdAt.compareTo(a.createdAt);
    });
    return List<TaskItem>.unmodifiable(result);
  }

  int _compare(TaskItem a, TaskItem b) {
    switch (sort) {
      case TaskSortField.createdAt:
        return a.createdAt.compareTo(b.createdAt);
      case TaskSortField.title:
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      case TaskSortField.lastUsed:
        final DateTime aTime = a.lastUsedAt ?? a.createdAt;
        final DateTime bTime = b.lastUsedAt ?? b.createdAt;
        return aTime.compareTo(bTime);
    }
  }
}
