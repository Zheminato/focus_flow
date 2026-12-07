import 'package:material_ui/material_ui.dart';

import 'plan_entry.dart';
import 'quadrant.dart';
import 'recurrence_rule.dart';

/// 一条重复计划「系列」。
///
/// 只存规则，不存每一期：具体的某一期是 `plans` 表里的一行，
/// 带上 [seriesId] 与 [occurrenceKey]。这样日历读的始终是同一张表，
/// 不会出现「单次计划」和「重复计划」两套互不相干的数据。
@immutable
class PlanSeries {
  const PlanSeries({
    required this.id,
    required this.title,
    required this.startAt,
    required this.rule,
    this.note = '',
    this.quadrant,
    this.endAt,
    this.allDay = false,
    this.archived = false,
    this.remindBeforeMinutes = PlanEntry.remindOff,
    this.remindDue = false,
    this.tagIds = const <String>[],
    required this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String title;

  /// 首期的开始时刻。后续每一期沿用这里的「时分」。
  final DateTime startAt;

  /// 首期的结束时刻；为空表示每期只有一个时刻
  final DateTime? endAt;

  final bool allDay;
  final String note;

  /// 系列默认归入的象限；`null` 表示整个系列都不进四象限。
  ///
  /// 每一期生成时继承这个值，因此改系列归类会影响之后生成的周期。
  final Quadrant? quadrant;
  final RecurrenceRule rule;

  /// 归档后停止生成未来实例，历史实例保留
  final bool archived;

  final int remindBeforeMinutes;
  final bool remindDue;

  /// 系列上的标签：每一期生成时继承下来，改系列就影响未来所有期
  final List<String> tagIds;

  final DateTime createdAt;
  final DateTime? updatedAt;

  /// 系列首期的槽位键
  String get firstKey => occurrenceKeyOf(DateUtils.dateOnly(startAt));

  /// 每期时长；没有结束时刻时为 null
  Duration? get duration => endAt?.difference(startAt);

  /// 某一期在日历上的开始时刻：日期取槽位，时分取首期。
  ///
  /// 全天任务统一落在当天 00:00，周视图按「全天」处理，不读时分。
  DateTime occurrenceStart(DateTime day) {
    final DateTime date = DateUtils.dateOnly(day);
    if (allDay) {
      return date;
    }
    return DateTime(
      date.year,
      date.month,
      date.day,
      startAt.hour,
      startAt.minute,
      startAt.second,
    );
  }

  /// 某一期的结束时刻
  DateTime? occurrenceEnd(DateTime day) {
    if (allDay) {
      // 全天任务在这一天结束时收尾，方便界面按「同一天」处理
      return DateUtils.dateOnly(day).add(const Duration(days: 1));
    }
    final Duration? span = duration;
    if (span == null || span <= Duration.zero) {
      return null;
    }
    return occurrenceStart(day).add(span);
  }

  /// 生成一期的计划实体。
  ///
  /// id 由 seriesId + 槽位键确定性推出：同一个槽位无论生成多少次都是同一行，
  /// 这是「重复生成幂等」最硬的一道保险（数据库唯一索引是第二道）。
  PlanEntry buildOccurrence(DateTime day, {DateTime? now}) {
    final DateTime date = DateUtils.dateOnly(day);
    final String key = occurrenceKeyOf(date);
    return PlanEntry(
      id: occurrenceIdFor(id, key),
      title: title,
      at: occurrenceStart(date),
      endAt: occurrenceEnd(date),
      allDay: allDay,
      note: note,
      quadrant: quadrant,
      seriesId: id,
      occurrenceKey: key,
      remindBeforeMinutes: remindBeforeMinutes,
      remindDue: remindDue,
      tagIds: tagIds,
      createdAt: now ?? DateTime.now(),
      updatedAt: now ?? DateTime.now(),
    );
  }

  /// 确定性实例 id
  static String occurrenceIdFor(String seriesId, String key) =>
      'plan_${seriesId}_$key';

  PlanSeries copyWith({
    String? title,
    String? note,
    Object? quadrant = _unset,
    DateTime? startAt,
    Object? endAt = _unset,
    bool? allDay,
    RecurrenceRule? rule,
    bool? archived,
    int? remindBeforeMinutes,
    bool? remindDue,
    List<String>? tagIds,
    DateTime? updatedAt,
  }) {
    return PlanSeries(
      id: id,
      title: title ?? this.title,
      note: note ?? this.note,
      quadrant: identical(quadrant, _unset)
          ? this.quadrant
          : quadrant as Quadrant?,
      startAt: startAt ?? this.startAt,
      endAt: identical(endAt, _unset) ? this.endAt : endAt as DateTime?,
      allDay: allDay ?? this.allDay,
      rule: rule ?? this.rule,
      archived: archived ?? this.archived,
      remindBeforeMinutes: remindBeforeMinutes ?? this.remindBeforeMinutes,
      remindDue: remindDue ?? this.remindDue,
      tagIds: tagIds ?? this.tagIds,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static const Object _unset = Object();

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'title': title,
      'startAt': startAt.toUtc().toIso8601String(),
      'endAt': endAt?.toUtc().toIso8601String(),
      'allDay': allDay,
      'note': note,
      'quadrant': quadrant?.name,
      'rule': rule.toJson(),
      'archived': archived,
      'remindBefore': remindBeforeMinutes,
      'remindDue': remindDue,
      'tagIds': tagIds,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt?.toUtc().toIso8601String(),
    };
  }

  static PlanSeries? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final Object? id = json['id'];
    final Object? title = json['title'];
    if (id is! String || id.isEmpty || title is! String || title.trim().isEmpty) {
      return null;
    }
    final DateTime? startAt = _date(json['startAt']);
    if (startAt == null) {
      return null;
    }
    final RecurrenceRule? rule = RecurrenceRule.fromJson(json['rule']);
    if (rule == null) {
      return null;
    }
    final Object? rawRemind = json['remindBefore'];
    final int remindBefore = rawRemind is int &&
            rawRemind >= 0 &&
            rawRemind <= PlanEntry.maxRemindMinutes
        ? rawRemind
        : PlanEntry.remindOff;
    return PlanSeries(
      id: id,
      title: title.trim(),
      startAt: startAt,
      endAt: _date(json['endAt']),
      allDay: json['allDay'] == true,
      note: json['note'] is String ? json['note']! as String : '',
      quadrant: _quadrantOf(json['quadrant']),
      rule: rule,
      archived: json['archived'] == true,
      remindBeforeMinutes: remindBefore,
      remindDue: json['remindDue'] == true,
      tagIds: _tagIdsOf(json['tagIds']),
      createdAt: _date(json['createdAt']) ?? startAt,
      updatedAt: _date(json['updatedAt']),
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

  static DateTime? _date(Object? value) {
    if (value is String) {
      return DateTime.tryParse(value)?.toLocal();
    }
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    return null;
  }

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
    return other is PlanSeries &&
        other.id == id &&
        other.title == title &&
        other.startAt == startAt &&
        other.endAt == endAt &&
        other.allDay == allDay &&
        other.note == note &&
        other.quadrant == quadrant &&
        other.rule == rule &&
        other.archived == archived &&
        other.remindBeforeMinutes == remindBeforeMinutes &&
        other.remindDue == remindDue &&
        PlanEntry.sameIds(other.tagIds, tagIds);
  }

  @override
  int get hashCode => Object.hash(
        id,
        title,
        startAt,
        endAt,
        allDay,
        note,
        quadrant,
        rule,
        archived,
        remindBeforeMinutes,
        remindDue,
        Object.hashAll(tagIds),
      );
}
