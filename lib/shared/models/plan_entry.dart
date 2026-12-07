import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../utils/time_compat.dart';
import 'plan_reminder.dart';
import 'quadrant.dart';

enum PlanSchedule { single, deadline, daily }

enum PlanStatus { pending, completed, abandoned }

/// A scheduled planner item, a daily series template, or one edited occurrence.
@immutable
class PlanEntry {
  const PlanEntry({
    required this.id,
    required this.title,
    required this.at,
    this.note = '',
    this.quadrant = Quadrant.importantNotUrgent,
    this.schedule = PlanSchedule.single,
    this.deadline,
    this.deadlineHasTime = false,
    bool isDone = false,
    PlanStatus? status,
    required this.createdAt,
    this.seriesId,
    this.occurrenceDay,
    this.chainOrdinal,
    this.chainTouched = false,
    this.suppressed = false,
    this.skipped = false,
    this.recurrenceSpec,
    this.seriesRevisions,
    this.seriesStopsOn,
    this.seriesArchived = false,
    this.reminderMinutes,
    this.reminderRules = const [],
  }) : status = status ?? (isDone ? PlanStatus.completed : PlanStatus.pending);

  final String id;
  final String title;

  /// Scheduled work time (or anchor time of a daily series).
  final DateTime at;
  final String note;
  final Quadrant quadrant;
  final PlanSchedule schedule;
  final PlanStatus status;
  final DateTime createdAt;

  /// Hard due moment, independent of the time at which work is scheduled.
  final DateTime? deadline;
  final bool deadlineHasTime;

  /// Date-only due dates remain actionable through the entire local date.
  DateTime? get effectiveDeadline => dueMoment(deadline, deadlineHasTime);

  bool isOverdueAt(DateTime instant) =>
      !isExcluded &&
      status == PlanStatus.pending &&
      (effectiveDeadline?.isBefore(instant) ?? false);

  static DateTime? dueMoment(DateTime? value, bool hasTime) {
    final local = value?.toLocal();
    if (local == null || hasTime) return local;
    return DateTime(
      local.year,
      local.month,
      local.day + 1,
    ).subtract(const Duration(microseconds: 1));
  }

  static bool inferDeadlineTime(DateTime? value) =>
      value != null && (value.hour != 23 || value.minute != 59);

  /// Template identity and logical original local date, unchanged by postponing.
  final String? seriesId;
  final DateTime? occurrenceDay;
  final int? chainOrdinal;
  final bool chainTouched;

  /// An explicitly deleted occurrence is retained as a private exclusion; it
  /// must not reappear when its template projects dates or after a sync/restore.
  final bool suppressed;

  /// An excluded recurrence exception, not abandonment of the task.
  final bool skipped;

  bool get isExcluded => suppressed || skipped;

  /// Versioned planner metadata; legacy daily templates have no explicit rule.
  final String? recurrenceSpec;

  /// Versioned fixed-rule snapshots keyed by effective original civil date.
  final String? seriesRevisions;
  final DateTime? seriesStopsOn;
  final bool seriesArchived;
  final int? reminderMinutes;
  final List<PlanReminder> reminderRules;

  Iterable<PlanReminder> get effectiveReminderRules => reminderRules.isNotEmpty
      ? reminderRules
      : [if (reminderMinutes case final int n) PlanReminder.scheduled(n)];

  bool get isDone => status == PlanStatus.completed;
  bool get isOccurrence => seriesId != null && occurrenceDay != null;
  DateTime get day => DateUtils.dateOnly(at.toLocal());

  PlanEntry copyWith({
    String? id,
    String? title,
    DateTime? at,
    String? note,
    Quadrant? quadrant,
    bool? isDone,
    PlanStatus? status,
    PlanSchedule? schedule,
    Object? deadline = _unset,
    bool? deadlineHasTime,
    String? seriesId,
    DateTime? occurrenceDay,
    int? chainOrdinal,
    bool? chainTouched,
    bool? suppressed,
    bool? skipped,
    Object? recurrenceSpec = _unset,
    Object? seriesRevisions = _unset,
    Object? seriesStopsOn = _unset,
    bool? seriesArchived,
    Object? reminderMinutes = _unset,
    List<PlanReminder>? reminderRules,
  }) {
    return PlanEntry(
      id: id ?? this.id,
      title: title ?? this.title,
      at: at ?? this.at,
      note: note ?? this.note,
      quadrant: quadrant ?? this.quadrant,
      status:
          status ??
          (isDone == null
              ? this.status
              : isDone
              ? PlanStatus.completed
              : PlanStatus.pending),
      schedule: schedule ?? this.schedule,
      deadline: identical(deadline, _unset)
          ? this.deadline
          : deadline as DateTime?,
      deadlineHasTime: deadlineHasTime ?? this.deadlineHasTime,
      createdAt: createdAt,
      seriesId: seriesId ?? this.seriesId,
      occurrenceDay: occurrenceDay ?? this.occurrenceDay,
      chainOrdinal: chainOrdinal ?? this.chainOrdinal,
      chainTouched: chainTouched ?? this.chainTouched,
      suppressed: suppressed ?? this.suppressed,
      skipped: skipped ?? this.skipped,
      recurrenceSpec: identical(recurrenceSpec, _unset)
          ? this.recurrenceSpec
          : recurrenceSpec as String?,
      seriesRevisions: identical(seriesRevisions, _unset)
          ? this.seriesRevisions
          : seriesRevisions as String?,
      seriesStopsOn: identical(seriesStopsOn, _unset)
          ? this.seriesStopsOn : seriesStopsOn as DateTime?,
      seriesArchived: seriesArchived ?? this.seriesArchived,
      reminderMinutes: identical(reminderMinutes, _unset)
          ? this.reminderMinutes
          : reminderMinutes as int?,
      reminderRules: reminderRules == null
          ? this.reminderRules
          : List.unmodifiable(reminderRules),
    );
  }

  static const _unset = Object();
  static const occurrencePrefix = '@ffocc/';
  static const chainPrefix = '@ffchain/';

  static bool isReservedOccurrenceId(String id) =>
      id.startsWith(occurrencePrefix) || id.startsWith(chainPrefix);

  /// Unlike fixed occurrences, the identity of a completion-based instance
  /// belongs to the sequence, not the date it first lands on.
  static String chainOccurrenceId(String seriesId, int ordinal) {
    if (seriesId.isEmpty || ordinal < 1) {
      throw ArgumentError('Invalid completion occurrence identity.');
    }
    return '$chainPrefix${Uri.encodeComponent(seriesId)}/$ordinal';
  }

  static ({String seriesId, int ordinal})? parseChainOccurrenceId(String id) {
    if (!id.startsWith(chainPrefix)) return null;
    final value = id.substring(chainPrefix.length);
    final slash = value.indexOf('/');
    if (slash < 1) return null;
    final ordinal = int.tryParse(value.substring(slash + 1));
    if (ordinal == null || ordinal < 1) return null;
    try {
      final seriesId = Uri.decodeComponent(value.substring(0, slash));
      return chainOccurrenceId(seriesId, ordinal) == id
          ? (seriesId: seriesId, ordinal: ordinal)
          : null;
    } on FormatException {
      return null;
    }
  }

  static String dayKey(DateTime day) => '${day.year}-${day.month}-${day.day}';

  static DateTime? parseDayKey(Object? key) {
    if (key is! String) return null;
    final parts = key.split('-');
    if (parts.length != 3) return null;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null ||
        year < 1 ||
        year > 9999 ||
        month == null ||
        month < 1 ||
        month > 12 ||
        day == null ||
        day < 1 ||
        day > 31)
      return null;
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }

  static String occurrenceId(String seriesId, DateTime day) =>
      '$occurrencePrefix${Uri.encodeComponent(seriesId)}/${dayKey(day)}';

  static ({String seriesId, DateTime day})? parseOccurrenceId(String id) {
    if (!id.startsWith(occurrencePrefix)) return null;
    final value = id.substring(occurrencePrefix.length);
    final separator = value.indexOf('/');
    if (separator <= 0) return null;
    final day = parseDayKey(value.substring(separator + 1));
    if (day == null) return null;
    try {
      final series = Uri.decodeComponent(value.substring(0, separator));
      if (occurrenceId(series, day) != id) return null;
      return (seriesId: series, day: day);
    } on FormatException {
      return null;
    }
  }

  /// Non-legacy fields are also stored as one nullable SQL column.
  Map<String, Object?> plannerMetadata() {
    return <String, Object?>{
      if (schedule != PlanSchedule.single) 'schedule': schedule.name,
      if (status == PlanStatus.abandoned) 'status': status.name,
      if (deadline != null) 'deadline': deadline!.toUtc().toIso8601String(),
      if (deadline != null) 'deadlineHasTime': deadlineHasTime,
      if (isOccurrence) 'seriesId': seriesId,
      if (isOccurrence) 'occurrenceDay': dayKey(occurrenceDay!),
      if (isOccurrence && chainOrdinal != null) 'r2ChainOrdinal': chainOrdinal,
      if (chainOrdinal != null && chainTouched) 'r2ChainTouched': true,
      if (isOccurrence && suppressed) 'suppressed': true,
      if (isOccurrence && skipped) 'r2SkippedV1': true,
      if (recurrenceSpec != null) 'r2RecurrenceV1': recurrenceSpec,
      if (!isOccurrence && seriesRevisions != null)
        'r2SeriesRevisionsV1': seriesRevisions,
      if (!isOccurrence && seriesStopsOn != null)
        'r2SeriesStopsOnV1': dayKey(seriesStopsOn!),
      if (!isOccurrence && seriesArchived) 'r2SeriesArchivedV1': true,
      if (reminderMinutes != null) 'r2ReminderMinutes': reminderMinutes,
      if (reminderRules.isNotEmpty)
        'r2ReminderRulesV1': reminderRules
            .map((rule) => rule.toJson())
            .toList(),
    };
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'title': title,
    'at': at.toUtc().toIso8601String(),
    'note': note,
    'quadrant': quadrant.name,
    'isDone': isDone,
    'createdAt': createdAt.toUtc().toIso8601String(),
    ...plannerMetadata(),
  };

  static PlanEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final title = json['title'];
    final at = parseCompatDateTime(json['at']);
    if (id is! String || id.isEmpty || title is! String || at == null)
      return null;
    final parsedId = parseOccurrenceId(id);
    final incomingParent = json['seriesId'];
    final incomingDate = parseDayKey(json['occurrenceDay']);
    // Logical identity comes from a valid canonical occurrence ID. Older
    // clients may have round-tripped the row while dropping metadata.
    final chain = parseChainOccurrenceId(id);
    if (id.startsWith(chainPrefix) &&
        (chain == null ||
            incomingParent != chain.seriesId ||
            incomingDate == null ||
            json['r2ChainOrdinal'] != chain.ordinal))
      return null;
    final fixed =
        parsedId != null &&
            (incomingParent == null || incomingParent == parsedId.seriesId) &&
            (incomingDate == null || incomingDate == parsedId.day)
        ? parsedId
        : null;
    final occurrence = chain == null
        ? fixed
        : (seriesId: chain.seriesId, day: incomingDate!);
    final date = parseCompatDateTime(json['deadline']);
    final scheduleName = json['schedule'];
    final schedule =
        occurrence != null || scheduleName == PlanSchedule.daily.name
        ? PlanSchedule.daily
        : scheduleName == PlanSchedule.deadline.name && date != null
        ? PlanSchedule.deadline
        : PlanSchedule.single;
    return PlanEntry(
      id: id,
      title: title,
      at: at,
      note: json['note'] is String ? json['note'] as String : '',
      status: json['status'] == PlanStatus.abandoned.name
          ? PlanStatus.abandoned
          : json['isDone'] == true ||
                json['status'] == PlanStatus.completed.name
          ? PlanStatus.completed
          : PlanStatus.pending,
      quadrant:
          Quadrant.values
              .where((value) => value.name == json['quadrant'])
              .firstOrNull ??
          Quadrant.importantNotUrgent,
      schedule: schedule,
      deadline: schedule == PlanSchedule.single ? null : date,
      deadlineHasTime:
          schedule != PlanSchedule.single &&
          date != null &&
          (json["deadlineHasTime"] == true ||
              (json["deadlineHasTime"] == null && inferDeadlineTime(date))),
      createdAt: parseCompatDateTime(json['createdAt']) ?? at,
      seriesId: occurrence?.seriesId,
      occurrenceDay: occurrence?.day,
      chainOrdinal: chain?.ordinal,
      chainTouched: chain != null && json['r2ChainTouched'] == true,
      suppressed: occurrence != null && json['suppressed'] == true,
      skipped: occurrence != null && json['r2SkippedV1'] == true,
      recurrenceSpec:
          schedule == PlanSchedule.daily &&
              occurrence == null &&
              json['r2RecurrenceV1'] is String
          ? json['r2RecurrenceV1'] as String
          : null,
      seriesRevisions: schedule == PlanSchedule.daily &&
              occurrence == null && json['r2SeriesRevisionsV1'] is String
          ? json['r2SeriesRevisionsV1'] as String
          : null,
      seriesStopsOn: schedule == PlanSchedule.daily && occurrence == null &&
              json['r2SeriesStopsOnV1'] is String
          ? parseDayKey(json['r2SeriesStopsOnV1'] as String) : null,
      seriesArchived: schedule == PlanSchedule.daily && occurrence == null &&
          json['r2SeriesArchivedV1'] == true,
      reminderRules: List.unmodifiable({
        if (json['r2ReminderRulesV1'] case final List values)
          for (final value in values)
            if (PlanReminder.fromJson(value) case final rule?) rule,
      }),
      reminderMinutes: switch (json['r2ReminderMinutes']) {
        final int m when m >= 0 => m,
        _ => null,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlanEntry &&
          other.id == id &&
          other.title == title &&
          other.at == at &&
          other.note == note &&
          other.quadrant == quadrant &&
          other.status == status &&
          other.schedule == schedule &&
          other.deadline == deadline &&
          other.deadlineHasTime == deadlineHasTime &&
          other.createdAt == createdAt &&
          other.seriesId == seriesId &&
          other.occurrenceDay == occurrenceDay &&
          other.chainOrdinal == chainOrdinal &&
          other.chainTouched == chainTouched &&
          other.suppressed == suppressed &&
          other.skipped == skipped &&
          other.recurrenceSpec == recurrenceSpec &&
          other.seriesRevisions == seriesRevisions &&
          other.seriesStopsOn == seriesStopsOn &&
          other.seriesArchived == seriesArchived &&
          other.reminderMinutes == reminderMinutes &&
          listEquals(other.reminderRules, reminderRules);

  @override
  int get hashCode => Object.hashAll([
    id,
    title,
    at,
    note,
    quadrant,
    status,
    schedule,
    deadline,
    deadlineHasTime,
    createdAt,
    seriesId,
    occurrenceDay,
    chainOrdinal,
    chainTouched,
    suppressed,
    skipped,
    recurrenceSpec,
    seriesRevisions,
    seriesStopsOn,
    seriesArchived,
    reminderMinutes,
    Object.hashAll(reminderRules),
  ]);
}
