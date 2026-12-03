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
///
/// V1.1.0 新增：
/// - [tagIds]：多标签关联（`tag` 那个老的单值字段保留，老数据照常能读）；
/// - [archived]：归档是软删除，历史计时记录仍能关联到这条任务；
/// - [lastUsedAt]：只在真正使用时更新，「按最近使用排序」才有意义。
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
    this.tagIds = const <String>[],
    this.archived = false,
    this.lastUsedAt,
  });

  final String id;
  final String title;

  /// 创建时间，只用于列表稳定排序，不代表任何「计划」
  final DateTime createdAt;

  /// 所属四象限
  final Quadrant quadrant;

  /// 分类标签，例如「工作」「学习」（V0.4.0 的单值标签，保留兼容）
  final String tag;

  final bool isDone;

  /// 这条待办自己的计时配置（模式 + 时长参数）
  final TaskTimerConfig timerConfig;

  /// 多标签关联（标签表的主键）
  final List<String> tagIds;

  /// 是否已归档。归档不是删除：计时历史与统计都不受影响
  final bool archived;

  /// 最近一次真正使用的时间（启动计时、完成一次专注时才更新）
  final DateTime? lastUsedAt;

  bool get hasTags => tagIds.isNotEmpty;

  TaskItem copyWith({
    String? title,
    Quadrant? quadrant,
    String? tag,
    bool? isDone,
    TaskTimerConfig? timerConfig,
    List<String>? tagIds,
    bool? archived,
    Object? lastUsedAt = _unset,
  }) {
    return TaskItem(
      id: id,
      title: title ?? this.title,
      createdAt: createdAt,
      quadrant: quadrant ?? this.quadrant,
      tag: tag ?? this.tag,
      isDone: isDone ?? this.isDone,
      timerConfig: timerConfig ?? this.timerConfig,
      tagIds: tagIds ?? this.tagIds,
      archived: archived ?? this.archived,
      lastUsedAt:
          identical(lastUsedAt, _unset) ? this.lastUsedAt : lastUsedAt as DateTime?,
    );
  }

  static const Object _unset = Object();

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'title': title,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'quadrant': quadrant.name,
      'tag': tag,
      'isDone': isDone,
      'timerConfig': timerConfig.toJson(),
      'tagIds': tagIds,
      'archived': archived,
      'lastUsedAt': lastUsedAt?.toUtc().toIso8601String(),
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
      tagIds: _tagIds(json['tagIds']),
      archived: json['archived'] == true,
      lastUsedAt: _dateOrNull(json['lastUsedAt']),
    );
  }

  static List<String> _tagIds(Object? value) {
    if (value is! List) {
      return const <String>[];
    }
    final List<String> result = <String>[];
    for (final Object? item in value) {
      if (item is String && item.isNotEmpty && !result.contains(item)) {
        result.add(item);
      }
    }
    return List<String>.unmodifiable(result);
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
        other.timerConfig == timerConfig &&
        other.archived == archived &&
        other.lastUsedAt == lastUsedAt &&
        _sameIds(other.tagIds, tagIds);
  }

  static bool _sameIds(List<String> a, List<String> b) {
    if (a.length != b.length) {
      return false;
    }
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        id,
        title,
        createdAt,
        quadrant,
        tag,
        isDone,
        timerConfig,
        archived,
        lastUsedAt,
        Object.hashAll(tagIds),
      );
}
