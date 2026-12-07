import 'package:material_ui/material_ui.dart';
import '../../shared/utils/time_compat.dart';

/// 收集箱中的一条记录：一个想法、一件待整理的事。
@immutable
class InboxNote {
  const InboxNote({
    required this.id,
    required this.content,
    required this.createdAt,
    this.category = '想法',
  });

  final String id;
  final String content;
  final DateTime createdAt;

  /// 简单分类，用于列表右侧的标签展示
  final String category;

  InboxNote copyWith({String? content, String? category}) {
    return InboxNote(
      id: id,
      content: content ?? this.content,
      createdAt: createdAt,
      category: category ?? this.category,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'content': content,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'category': category,
    };
  }

  /// 从 JSON 还原，数据不可用时返回 null（由上层跳过这一条）
  static InboxNote? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final Object? id = json['id'];
    final Object? content = json['content'];
    if (id is! String || id.isEmpty || content is! String) {
      return null;
    }
    final Object? rawDate = json['createdAt'];
    final DateTime? createdAt = rawDate is String
        ? parseCompatDateTime(rawDate)
        : null;
    if (createdAt == null) {
      return null;
    }
    return InboxNote(
      id: id,
      content: content,
      createdAt: createdAt,
      category: json['category'] is String ? json['category']! as String : '想法',
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is InboxNote &&
        other.id == id &&
        other.content == content &&
        other.createdAt == createdAt &&
        other.category == category;
  }

  @override
  int get hashCode => Object.hash(id, content, createdAt, category);
}
