import 'package:material_ui/material_ui.dart';
import '../../shared/utils/time_compat.dart';

import 'quadrant.dart';

/// 一条「计划」。
///
/// 计划是「某天某个时刻要做的一件事」，可以分象限、可以标记完成，
/// 四象限页和首页的「今天的事」都读这份数据。
///
/// 与「计时」的关系是：完全无关。
/// 计时页放的是「高数 45 分钟」这类可以反复用的计时项，不进计划、不进四象限。
@immutable
class PlanEntry {
  const PlanEntry({
    required this.id,
    required this.title,
    required this.at,
    this.note = '',
    this.quadrant = Quadrant.importantNotUrgent,
    this.isDone = false,
    required this.createdAt,
  });

  final String id;

  final String title;

  /// 计划时刻（含日期与具体时间）
  final DateTime at;

  /// 备注，可为空
  final String note;

  /// 所属四象限
  final Quadrant quadrant;

  final bool isDone;

  final DateTime createdAt;

  /// 所属日期（只保留年月日），用于按天分组
  DateTime get day => DateUtils.dateOnly(at);

  PlanEntry copyWith({
    String? title,
    DateTime? at,
    String? note,
    Quadrant? quadrant,
    bool? isDone,
  }) {
    return PlanEntry(
      id: id,
      title: title ?? this.title,
      at: at ?? this.at,
      note: note ?? this.note,
      quadrant: quadrant ?? this.quadrant,
      isDone: isDone ?? this.isDone,
      createdAt: createdAt,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'title': title,
      'at': at.toUtc().toIso8601String(),
      'note': note,
      'quadrant': quadrant.name,
      'isDone': isDone,
      'createdAt': createdAt.toUtc().toIso8601String(),
    };
  }

  /// 返回 null 表示这条数据不可用，由上层跳过，不影响其余条目。
  static PlanEntry? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final Object? id = json['id'];
    final Object? title = json['title'];
    final Object? at = json['at'];
    if (id is! String || id.isEmpty || title is! String) {
      return null;
    }
    final DateTime? atTime = at is String ? parseCompatDateTime(at) : null;
    if (atTime == null) {
      return null;
    }
    final Object? createdAt = json['createdAt'];
    final DateTime? createdTime = parseCompatDateTime(createdAt);
    return PlanEntry(
      id: id,
      title: title,
      at: atTime,
      note: json['note'] is String ? json['note']! as String : '',
      quadrant: _quadrantOf(json['quadrant']),
      isDone: json['isDone'] == true,
      createdAt: createdTime ?? atTime,
    );
  }

  static Quadrant _quadrantOf(Object? value) {
    if (value is String) {
      for (final Quadrant quadrant in Quadrant.values) {
        if (quadrant.name == value) {
          return quadrant;
        }
      }
    }
    return Quadrant.importantNotUrgent;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is PlanEntry &&
        other.id == id &&
        other.title == title &&
        other.at == at &&
        other.note == note &&
        other.quadrant == quadrant &&
        other.isDone == isDone &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode =>
      Object.hash(id, title, at, note, quadrant, isDone, createdAt);
}
