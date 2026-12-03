import '../../shared/models/tag.dart';

/// 标签定义的数据访问接口。
///
/// 职责边界：**这里只管标签本身**（名字、颜色、顺序、归属），
/// 「哪个计划 / 计时项挂了哪些标签」由各自的仓储随实体一起读写。
/// 每张表各有一个写入方，避免同一份关联被两个仓储各写一遍而对不上。
abstract interface class TagRepository {
  /// 某一套（计划 / 计时项）的全部标签，按 sort_order 升序
  List<Tag> readAll(TagScope scope);

  /// 两套合在一起的全量标签（备份、同步、导入导出用）
  List<Tag> readAllScopes();

  /// 按 id 查找（跨两套，id 全局唯一）
  Tag? findById(String id);

  /// 按名称查找（同一套内去重时用，大小写不敏感）
  Tag? findByName(String name, TagScope scope);

  void insert(Tag tag);

  void update(Tag tag);

  /// 删除标签本身。实体侧的关联由 AppState 摘掉，实体不删。
  bool delete(String id);
}

/// 内存实现（测试与演示用）。
class InMemoryTagRepository implements TagRepository {
  InMemoryTagRepository([List<Tag> tags = const <Tag>[]])
    : _tags = List<Tag>.of(tags);

  final List<Tag> _tags;

  @override
  List<Tag> readAll(TagScope scope) {
    final List<Tag> sorted = _tags
        .where((Tag tag) => tag.scope == scope)
        .toList()
      ..sort((Tag a, Tag b) => a.sortOrder.compareTo(b.sortOrder));
    return List<Tag>.unmodifiable(sorted);
  }

  @override
  List<Tag> readAllScopes() {
    final List<Tag> sorted = List<Tag>.of(_tags)
      ..sort((Tag a, Tag b) => a.sortOrder.compareTo(b.sortOrder));
    return List<Tag>.unmodifiable(sorted);
  }

  @override
  Tag? findById(String id) {
    for (final Tag tag in _tags) {
      if (tag.id == id) {
        return tag;
      }
    }
    return null;
  }

  @override
  Tag? findByName(String name, TagScope scope) {
    final String key = name.trim().toLowerCase();
    for (final Tag tag in _tags) {
      if (tag.scope == scope && tag.name.toLowerCase() == key) {
        return tag;
      }
    }
    return null;
  }

  @override
  void insert(Tag tag) {
    _tags.add(tag);
  }

  @override
  void update(Tag tag) {
    final int index = _tags.indexWhere((Tag item) => item.id == tag.id);
    if (index != -1) {
      _tags[index] = tag;
    }
  }

  @override
  bool delete(String id) {
    final int index = _tags.indexWhere((Tag item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _tags.removeAt(index);
    return true;
  }
}
