import '../../../../app/state/app_state.dart';
import '../../../../shared/models/inbox_note.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/models/plan_reminder.dart';
import '../../../../shared/models/quadrant.dart';
import 'natural_plan_parser.dart';
import '../../../reminders/r2/reminder_defaults.dart';

/// The interpretation and validation used by every R2 create surface.
Future<PlanEntry?> commitR2PlanDraft(
  AppState state,
  PlanIntakeDraft draft, {
  InboxNote? originatingNote,
  String? id,
}) async {
  const date = PlanIntakeField.scheduleDate;
  const time = PlanIntakeField.scheduleTime;
  final day = draft.value<DateTime>(date);
  final minutes = draft.value<int>(time);
  final dueDay = draft.value<DateTime>(PlanIntakeField.deadlineDate);
  final dueMinutes = draft.value<int>(PlanIntakeField.deadlineTime);
  if (!draft.canSubmit ||
      day == null ||
      minutes == null ||
      (dueDay == null && dueMinutes != null))
    return null;
  DateTime civil(DateTime day, int minutes) =>
      DateTime(day.year, day.month, day.day, minutes ~/ 60, minutes % 60);
  final due = dueDay == null ? null : civil(dueDay, dueMinutes ?? 0);
  final rule = draft.recurrenceRule;
  final explicit = draft.value<int>(PlanIntakeField.reminderMinutes);
  final lead =
      explicit ??
      (!draft.allowsDefaultReminder
          ? null
          : draft.defaultReminderResolved
          ? draft.defaultReminderMinutes
          : await R2ReminderDefaults.read());
  return state.createPlanCommitted(
    id: id,
    originatingNote: originatingNote,
    recurrence: rule,
    reminderMinutes: lead,
    reminderRules: [
      if (draft.additionalReminders.isNotEmpty && lead != null)
        PlanReminder.scheduled(lead),
      ...draft.additionalReminders,
    ],
    title: draft.title,
    quadrant:
        draft.value<Quadrant>(PlanIntakeField.quadrant) ??
        Quadrant.importantNotUrgent,
    at: civil(day, minutes),
    deadline: due,
    deadlineHasTime: dueMinutes != null,
    schedule: rule != null
        ? PlanSchedule.daily
        : due == null
        ? PlanSchedule.single
        : PlanSchedule.deadline,
  );
}
