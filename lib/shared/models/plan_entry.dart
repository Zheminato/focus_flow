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
///
/// V1.1.0 起计划还承载三件事，字段全部可选，老数据读出来就是原来的样子：
/// - **时间段**：[endAt] 为空表示只有一个时刻，有值就是一段；
/// - **重复**：[seriesId] + [occurrenceKey] 标明这一期属于哪个系列的哪个槽位；
/// - **未安排**：[scheduled] 为 false 时 `at` 只是占位，日历不展示它。
///
/// V1.1.1 起 [quadrant] 可空：`null` 是明确的「未归类」状态，表示这条计划
/// 不进入任何象限；新建计划默认就是未归类，只有用户主动选择象限才归类。
@immutable
class PlanEntry {
  const PlanEntry({
    required this.id,
    required this.title,
    required this.at,
    this.note = '',
    this.quadrant,
    this.isDone = false,
    required this.createdAt,
    this.endAt,
    this.allDay = false,
    this.scheduled = true,
    this.seriesId,
    this.occurrenceKey,
    this.isException = false,
    this.archived = false,
    this.remindBeforeMinutes = remindOff,
    this.remindDue = false,
    this.tagIds = const <String>[],
    this.lastUsedAt,
    this.updatedAt,
  });

  /// 「不提醒」的哨兵值。用 -1 而不是 0：0 表示「开始的那一刻提醒」。
  static const int remindOff = -1;

  final String id;

  final String title;

  /// 计划时刻（含日期与具体时间）。
  ///
  /// [scheduled] 为 false 时这里只是创建时刻的占位，不参与排序与日历。
  final DateTime at;

  /// 备注，可为空
  final String note;

  /// 所属四象限。
  ///
  /// `null` 表示**未归类**：这条计划不出现在任何象限列表里。
  /// 不要用某个真实象限当默认值——那会让「没选过」和「选了重要但不紧急」
  /// 变成同一件事，用户也就无法表达「这条不进四象限」。
  final Quadrant? quadrant;

  /// 是否已归类到某个象限
  bool get inQuadrant => quadrant != null;

  final bool isDone;

  final DateTime createdAt;

  /// 结束时刻；为空表示「只有一个时刻」
  final DateTime? endAt;

  /// 全天任务：周视图放在顶部全天区，不占时间轴
  final bool allDay;

  /// 是否已经安排到具体日期。false = 未安排任务
  final bool scheduled;

  /// 所属重复系列；单次计划为空
  final String? seriesId;

  /// 系列内的槽位键（`yyyy-MM-dd`）。
  ///
  /// 移动某一期只改 [at]，**不改这个键**——原日期因此不会再次生成。
  final String? occurrenceKey;

  /// 这一期被单独改过：「修改整个系列」时必须跳过，不能静默覆盖
  final bool isException;

  /// 归档：不删除、不丢历史，只是从普通列表与日历里隐藏
  final bool archived;

  /// 开始前提醒的分钟数；[remindOff] 表示关闭
  final int remindBeforeMinutes;

  /// 到期提醒开关
  final bool remindDue;

  /// 挂在这一条计划上的标签 id（属于计划那一套标签）
  final List<String> tagIds;

  /// 最近一次「真正用到」这条计划的时刻。
  ///
  /// 只在用户编辑、完成、开始计时这类有效操作时更新；
  /// 打开列表、翻日历都不算，否则「按最近使用排序」会退化成「按查看排序」。
  final DateTime? lastUsedAt;

  /// 最后修改时间（同步与冲突裁决用）
  final DateTime? updatedAt;

  /// 所属日期（只保留年月日），用于按天分组
  DateTime get day => DateUtils.dateOnly(at);

  /// 是否是重复计划的一期
  bool get isRecurring => seriesId != null;

  /// 有没有具体时间段
  bool get hasSpan => endAt != null && endAt!.isAfter(at);

  /// 是否设置了开始前提醒
  bool get hasLeadReminder =>
      remindBeforeMinutes >= 0 && remindBeforeMinutes <= maxRemindMinutes;

  /// 提前提醒的上限：7 天。再长就不叫「开始前提醒」了。
  static const int maxRemindMinutes = 7 * 24 * 60;

  PlanEntry copyWith({
    String? title,
    DateTime? at,
    String? note,
    Object? quadrant = _unset,
    bool? isDone,
    Object? endAt = _unset,
    bool? allDay,
    bool? scheduled,
    Object? seriesId = _unset,
    Object? occurrenceKey = _unset,
    bool? isException,
    bool? archived,
    int? remindBeforeMinutes,
    bool? remindDue,
    List<String>? tagIds,
    Object? lastUsedAt = _unset,
    DateTime? updatedAt,
  }) {
    return PlanEntry(
      id: id,
      title: title ?? this.title,
      at: at ?? this.at,
      note: note ?? this.note,
      quadrant: identical(quadrant, _unset)
          ? this.quadrant
          : quadrant as Quadrant?,
      isDone: isDone ?? this.isDone,
      createdAt: createdAt,
      endAt: identical(endAt, _unset) ? this.endAt : endAt as DateTime?,
      allDay: allDay ?? this.allDay,
      scheduled: scheduled ?? this.scheduled,
      seriesId:
          identical(seriesId, _unset) ? this.seriesId : seriesId as String?,
      occurrenceKey: identical(occurrenceKey, _unset)
          ? this.occurrenceKey
          : occurrenceKey as String?,
      isException: isException ?? this.isException,
      archived: archived ?? this.archived,
      remindBeforeMinutes: remindBeforeMinutes ?? this.remindBeforeMinutes,
      remindDue: remindDue ?? this.remindDue,
      tagIds: tagIds ?? this.tagIds,
      lastUsedAt: identical(lastUsedAt, _unset)
          ? this.lastUsedAt
          : lastUsedAt as DateTime?,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static const Object _unset = Object();

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'title': title,
      'at': at.toUtc().toIso8601String(),
      'note': note,
      'quadrant': quadrant?.name,
      'isDone': isDone,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'endAt': endAt?.toUtc().toIso8601String(),
      'allDay': allDay,
      'scheduled': scheduled,
      'seriesId': seriesId,
      'occurrenceKey': occurrenceKey,
      'isException': isException,
      'archived': archived,
      'remindBefore': remindBeforeMinutes,
      'remindDue': remindDue,
      'tagIds': tagIds,
      'lastUsedAt': lastUsedAt?.toUtc().toIso8601String(),
      'updatedAt': updatedAt?.toUtc().toIso8601String(),
    };
  }

  /// 返回 null 表示这条数据不可用，由上层跳过，不影响其余条目。
  ///
  /// 兼容 V1.0.0 及更早的备份：没有新字段时按「单次、已安排、无提醒」读入。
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
    final DateTime? endAt = parseCompatDateTime(json['endAt']);
    final Object? rawSeries = json['seriesId'];
    final Object? rawKey = json['occurrenceKey'];
    final Object? rawUpdated = json['updatedAt'];
    return PlanEntry(
      id: id,
      title: title,
      at: atTime,
      note: json['note'] is String ? json['note']! as String : '',
      quadrant: _quadrantOf(json['quadrant']),
      isDone: json['isDone'] == true,
      createdAt: createdTime ?? atTime,
      endAt: endAt,
      allDay: json['allDay'] == true,
      scheduled: json['scheduled'] != false,
      seriesId: rawSeries is String && rawSeries.isNotEmpty ? rawSeries : null,
      occurrenceKey: rawKey is String && rawKey.isNotEmpty ? rawKey : null,
      isException: json['isException'] == true,
      archived: json['archived'] == true,
      remindBeforeMinutes: _remind(json['remindBefore']),
      remindDue: json['remindDue'] == true,
      tagIds: _tagIdsOf(json['tagIds']),
      lastUsedAt: parseCompatDateTime(json['lastUsedAt']),
      updatedAt: parseCompatDateTime(rawUpdated),
    );
  }

  static List<String> _tagIdsOf(Object? value) {
    if (value is! List) {
      return const <String>[];
    }
    final List<String> ids = <String>[];
    for (final Object? item in value) {
      if (item is String && item.isNotEmpty && !ids.contains(item)) {
        ids.add(item);
      }
    }
    return List<String>.unmodifiable(ids);
  }

  static int _remind(Object? value) {
    if (value is int && value >= 0 && value <= maxRemindMinutes) {
      return value;
    }
    if (value is num && value >= 0 && value <= maxRemindMinutes) {
      return value.toInt();
    }
    return remindOff;
  }

  /// 兼容 V1.0.0 与更早的备份：没有 `quadrant` 键时读成「未归类」。
  ///
  /// 老备份里这一条本来也没有「进不进象限」的语义，按未归类处理最安全：
  /// 归到某个具体象限反而是替用户做了一个他没做过的决定。
  static Quadrant? _quadrantOf(Object? value) {
    if (value is String) {
      for (final Quadrant quadrant in Quadrant.values) {
        if (quadrant.name == value) {
          return quadrant;
        }
      }
    }
    return null;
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
        other.createdAt == createdAt &&
        other.endAt == endAt &&
        other.allDay == allDay &&
        other.scheduled == scheduled &&
        other.seriesId == seriesId &&
        other.occurrenceKey == occurrenceKey &&
        other.isException == isException &&
        other.archived == archived &&
        other.remindBeforeMinutes == remindBeforeMinutes &&
        other.remindDue == remindDue &&
        _sameIds(other.tagIds, tagIds) &&
        other.lastUsedAt == lastUsedAt;
  }

  /// 标签 id 列表的相等判断（列表自带 == 是引用比较，这里按内容比）
  static bool sameIds(List<String> a, List<String> b) => _sameIds(a, b);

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
        at,
        note,
        quadrant,
        isDone,
        createdAt,
        endAt,
        allDay,
        scheduled,
        seriesId,
        occurrenceKey,
        isException,
        archived,
        remindBeforeMinutes,
        remindDue,
        Object.hashAll(tagIds),
        lastUsedAt,
      );
}
