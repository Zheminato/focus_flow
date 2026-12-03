import 'package:material_ui/material_ui.dart';

/// 标签归属的两套命名空间。
///
/// 计划和计时项各自一套标签，**互不相通**：计划里的「工作」和计时项里的
/// 「工作」是两条独立记录，改名、换色、删除都只影响自己那一套。
/// 这样做是因为两者的语义不同——计划上的标签是「这件事属于什么」，
/// 用在日历着色和筛选上；计时项上的标签只是给自己的一个小标记。
enum TagScope {
  /// 计划标签：日历着色、计划页筛选
  plan,

  /// 计时项标签：只在计时页出现，存在感刻意做得很轻
  task,
}

/// 一个标签。
///
/// 标签是「多对多」的：一个计划可以同时属于「工作」「学习」，
/// 所以关联关系放在 `plan_tags` / `task_tags` 表里，标签本身只描述自己。
@immutable
class Tag {
  const Tag({
    required this.id,
    required this.name,
    required this.color,
    required this.createdAt,
    this.scope = TagScope.plan,
    this.sortOrder = 0,
  });

  final String id;
  final String name;

  /// ARGB 颜色的整数值（`0xFF4F7A5B` 这种），存库不存字符串
  final int color;

  final DateTime createdAt;

  /// 属于计划还是计时项
  final TagScope scope;

  final int sortOrder;

  Color get displayColor => Color(color);

  bool get forPlan => scope == TagScope.plan;

  Tag copyWith({
    String? name,
    int? color,
    int? sortOrder,
    TagScope? scope,
  }) {
    return Tag(
      id: id,
      name: name ?? this.name,
      color: color ?? this.color,
      createdAt: createdAt,
      scope: scope ?? this.scope,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'name': name,
      'color': color,
      'scope': scope.name,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'sortOrder': sortOrder,
    };
  }

  static Tag? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final Object? id = json['id'];
    final Object? name = json['name'];
    if (id is! String || id.isEmpty || name is! String || name.trim().isEmpty) {
      return null;
    }
    final Object? createdAt = json['createdAt'];
    final DateTime created = createdAt is String
        ? (DateTime.tryParse(createdAt)?.toLocal() ?? DateTime.now())
        : DateTime.now();
    return Tag(
      id: id,
      name: name.trim(),
      color: _colorOf(json['color']),
      createdAt: created,
      scope: scopeOf(json['scope']),
      sortOrder: json['sortOrder'] is int ? json['sortOrder']! as int : 0,
    );
  }

  /// 老数据没有 scope 字段：V1.1.0 之前没有标签，备份里出现的都按计划标签读。
  static TagScope scopeOf(Object? value) {
    if (value is String) {
      for (final TagScope scope in TagScope.values) {
        if (scope.name == value) {
          return scope;
        }
      }
    }
    return TagScope.plan;
  }

  static int _colorOf(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return defaultColors.first;
  }

  /// 新标签的候选配色。都是低饱和度的，跟现有极简风格一致。
  static const List<int> defaultColors = <int>[
    0xFF5B7A9D, // 雾蓝
    0xFF6E8C6A, // 苔绿
    0xFFB08968, // 陶土
    0xFF9A7AA0, // 藕紫
    0xFFC08A5E, // 琥珀
    0xFF7D8C99, // 石墨
  ];

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is Tag &&
        other.id == id &&
        other.name == name &&
        other.color == color &&
        other.scope == scope &&
        other.sortOrder == sortOrder;
  }

  @override
  int get hashCode => Object.hash(id, name, color, scope, sortOrder);
}
