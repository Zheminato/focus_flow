import 'package:material_ui/material_ui.dart';

/// 一个任务标签。
///
/// 标签是「多对多」的：一个任务可以同时属于「工作」「学习」，
/// 所以关联关系放在 `task_tags` 表里，标签本身只描述自己。
@immutable
class TaskTag {
  const TaskTag({
    required this.id,
    required this.name,
    required this.color,
    required this.createdAt,
    this.sortOrder = 0,
  });

  final String id;
  final String name;

  /// ARGB 颜色的整数值（`0xFF4F7A5B` 这种），存库不存字符串
  final int color;

  final DateTime createdAt;
  final int sortOrder;

  Color get displayColor => Color(color);

  TaskTag copyWith({
    String? name,
    int? color,
    int? sortOrder,
  }) {
    return TaskTag(
      id: id,
      name: name ?? this.name,
      color: color ?? this.color,
      createdAt: createdAt,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'name': name,
      'color': color,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'sortOrder': sortOrder,
    };
  }

  static TaskTag? fromJson(Object? json) {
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
    return TaskTag(
      id: id,
      name: name.trim(),
      color: _colorOf(json['color']),
      createdAt: created,
      sortOrder: json['sortOrder'] is int ? json['sortOrder']! as int : 0,
    );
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
    return other is TaskTag &&
        other.id == id &&
        other.name == name &&
        other.color == color &&
        other.sortOrder == sortOrder;
  }

  @override
  int get hashCode => Object.hash(id, name, color, sortOrder);
}
