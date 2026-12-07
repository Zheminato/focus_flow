import '../../../shared/models/plan_entry.dart';
import '../../../shared/models/plan_reminder.dart';
import '../../date_events/r2/date_event.dart';

enum R2NoticeKind { plan, dateEvent }

/// A reminder delivery belongs to a concrete occurrence and due instant.
class R2Notice {
  const R2Notice({
    required this.kind,
    required this.targetId,
    required this.occurrence,
    required this.due,
    required this.title,
  });

  final R2NoticeKind kind;
  final String targetId;
  final String occurrence;
  final DateTime due;
  final String title;

  String get key =>
      '${kind.name}/${Uri.encodeComponent(targetId)}/'
      '${Uri.encodeComponent(occurrence)}/${due.microsecondsSinceEpoch}';
}

bool _inside(DateTime due, DateTime start, DateTime end) =>
    !due.isBefore(start) && due.isBefore(end);

R2Notice? r2PlanNotice(
  PlanEntry plan, {
  required DateTime start,
  required DateTime end,
}) {
  return r2PlanNotices(plan, start: start, end: end).firstOrNull;
}

Iterable<R2Notice> r2PlanNotices(
  PlanEntry plan, {
  required DateTime start,
  required DateTime end,
}) sync* {
  if (plan.isExcluded || plan.status != PlanStatus.pending) return;
  final instants = <int>{};
  for (final rule in plan.effectiveReminderRules) {
    if (!rule.isValid) continue;
    final due = switch (rule.basis) {
      PlanReminderBasis.scheduled => plan.at.subtract(
        Duration(minutes: rule.minutes!),
      ),
      PlanReminderBasis.deadline => plan.effectiveDeadline?.subtract(
        Duration(minutes: rule.minutes!),
      ),
      PlanReminderBasis.absolute => rule.at,
    };
    if (due == null ||
        !_inside(due, start, end) ||
        !instants.add(due.microsecondsSinceEpoch)) {
      continue;
    }
    yield R2Notice(
      kind: R2NoticeKind.plan,
      targetId: plan.id,
      occurrence: plan.occurrenceDay == null
          ? plan.id
          : PlanEntry.dayKey(plan.occurrenceDay!),
      due: due,
      title: plan.title,
    );
  }
}

R2Notice? r2DateEventNotice(
  R2DateEvent event, {
  required DateTime start,
  required DateTime end,
}) {
  final time = event.reminderMinutesOfDay;
  if (event.archived || time == null) return null;
  // Align occurrence dates to the local delivery window; subtract civil
  // days rather than fixed 24-hour intervals across DST or year boundaries.
  final localStart = start.toLocal();
  final shiftedStart = DateTime(
    localStart.year,
    localStart.month,
    localStart.day + event.reminderLeadDays,
  );
  if (shiftedStart.year > 9999) return null;
  final original = evaluateR2DateEvent(
    event,
    R2CivilDate.fromLocal(shiftedStart),
  ).day;
  final due = DateTime(
    original.year,
    original.month,
    original.day - event.reminderLeadDays,
    time ~/ 60,
    time % 60,
  );
  if (!_inside(due, start, end)) return null;
  return R2Notice(
    kind: R2NoticeKind.dateEvent,
    targetId: event.id,
    occurrence: original.toString(),
    due: due,
    title: event.title,
  );
}
