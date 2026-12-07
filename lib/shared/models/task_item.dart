import 'package:material_ui/material_ui.dart';
import '../../shared/utils/time_compat.dart';

import 'quadrant.dart';
import 'task_timer_config.dart';

/// 一条待办事项。
///
/// V0.4.0 起待办与「计划」彻底分开：
/// - 待办只管「要做什么 + 用哪种计时」，不绑定日期，也不会因为跨天而消失；
/// - 日期与日程安排属于 `PlanEntry`，由计划页单独管理。
///
/// 数据来源由仓储决定（SharedPreferences 的轻量 JSON 存储），
/// 模型本身只描述「一条待办长什么样」，不关心存在哪。
@immutable
class TaskItem {
  const TaskItem({
    required this.id,
    required this.title,
    required this.createdAt,
    this.quadrant = Quadrant.importantNotUrgent,
    this.tag = '工作',
    this.isDone = false,
    this.timerConfig = const TaskTimerConfig(),
  });

  final String id;
  final String title;

  /// 创建时间，只用于列表稳定排序，不代表任何「计划」
  final DateTime createdAt;

  /// 所属四象限
  final Quadrant quadrant;

  /// 分类标签，例如「工作」「学习」
  final String tag;

  final bool isDone;

  /// 这条待办自己的计时配置（模式 + 时长参数）
  final TaskTimerConfig timerConfig;

  TaskItem copyWith({
    String? title,
    Quadrant? quadrant,
    String? tag,
    bool? isDone,
    TaskTimerConfig? timerConfig,
  }) {
    return TaskItem(
      id: id,
      title: title ?? this.title,
      createdAt: createdAt,
      quadrant: quadrant ?? this.quadrant,
      tag: tag ?? this.tag,
      isDone: isDone ?? this.isDone,
      timerConfig: timerConfig ?? this.timerConfig,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'title': title,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'quadrant': quadrant.name,
      'tag': tag,
      'isDone': isDone,
      'timerConfig': timerConfig.toJson(),
    };
  }

  /// 从 JSON 还原单条待办。
  ///
  /// 兼容三档老数据：
  /// - V0.3.x：没有 `timerConfig`，回落到默认正计时；
  /// - V0.3.x～V0.4.0 早期：用 `scheduledAt` 表示日期，这里当作创建时间读入，
  ///   保证升级后列表顺序不乱、数据不丢；
  /// - 当前：写 `createdAt`。
  ///
  /// 返回 null 表示这条数据不可用，由上层跳过，不影响其余条目。
  static TaskItem? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final Object? id = json['id'];
    final Object? title = json['title'];
    if (id is! String || id.isEmpty || title is! String) {
      return null;
    }
    final DateTime? createdAt =
        _dateOrNull(json['createdAt']) ?? _dateOrNull(json['scheduledAt']);
    if (createdAt == null) {
      return null;
    }
    return TaskItem(
      id: id,
      title: title,
      createdAt: createdAt,
      quadrant: _quadrantOf(json['quadrant']),
      tag: json['tag'] is String ? json['tag']! as String : '工作',
      isDone: json['isDone'] == true,
      timerConfig: TaskTimerConfig.fromJson(json['timerConfig']),
    );
  }

  static DateTime? _dateOrNull(Object? value) {
    if (value is String) {
      return parseCompatDateTime(value);
    }
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    return null;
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
    return other is TaskItem &&
        other.id == id &&
        other.title == title &&
        other.createdAt == createdAt &&
        other.quadrant == quadrant &&
        other.tag == tag &&
        other.isDone == isDone &&
        other.timerConfig == timerConfig;
  }

  @override
  int get hashCode =>
      Object.hash(id, title, createdAt, quadrant, tag, isDone, timerConfig);
}
