import '../../../app/state/app_state.dart';
import '../../../shared/models/plan_entry.dart';
import '../../date_events/r2/date_event.dart';
import 'search_index.dart';

/// Shared desktop search projection. Uses AppState to apply the same
/// exclusion and recurrence policies as the planner.
SearchIndex buildFocusFlowSearchIndex(
  AppState state, {
  Iterable<R2DateEvent> dateEvents = const [],
}) => SearchIndex(
  snapshotFocusFlowSearchDocuments(state, dateEvents: dateEvents),
);

/// Snapshot only immutable search values on the UI isolate. The worker never
/// sees app state, database repositories, listeners or live models.
List<SearchDocument> snapshotFocusFlowSearchDocuments(
  AppState state, {
  Iterable<R2DateEvent> dateEvents = const [],
}) => List<SearchDocument>.unmodifiable([
  for (final plan in state.searchablePlanRecords)
    SearchDocument(
      target: SearchTarget(
        SearchSource.plan,
        plan.id,
        seriesId: plan.seriesId,
        occurrenceKey: plan.occurrenceDay == null
            ? null
            : PlanEntry.dayKey(plan.occurrenceDay!),
      ),
      title: plan.title,
      planSeriesKey:
          plan.seriesId ??
          (plan.schedule == PlanSchedule.daily && !plan.isOccurrence
              ? plan.id
              : null),
      notes: plan.note,
      category: plan.quadrant.label,
      keywords: [
        plan.quadrant.shortLabel,
        if (plan.isOccurrence) "重复计划 重复实例",
        if (plan.schedule == PlanSchedule.daily && !plan.isOccurrence)
          "重复计划 重复系列",
        if (plan.recurrenceSpec != null) "重复计划",
      ].join(" "),
      status: switch (plan.status) {
        PlanStatus.pending => '未完成',
        PlanStatus.completed => '已完成',
        PlanStatus.abandoned => '已放弃',
      },
    ),
  for (final note in state.notes)
    SearchDocument(
      target: SearchTarget(SearchSource.inbox, note.id),
      title: note.content.split('\n').first,
      notes: note.content,
      category: note.category,
    ),
  for (final task in state.tasks)
    SearchDocument(
      target: SearchTarget(SearchSource.timerTemplate, task.id),
      title: task.title,
      notes: task.tag,
    ),
  for (final group in state.timerGroups)
    SearchDocument(
      target: SearchTarget(SearchSource.timerGroup, group.id),
      title: group.title,
    ),
  for (final event in dateEvents)
    SearchDocument(
      target: SearchTarget(SearchSource.dateEvent, event.id),
      title: event.title,
      notes: event.note,
      archived: event.archived,
      status: event.archived ? '已归档' : '使用中',
      category: switch (event.kind) {
        R2DateEventKind.countdown => '倒数日',
        R2DateEventKind.anniversary => '纪念日',
        R2DateEventKind.birthday => '生日',
      },
      keywords: event.originalDay.toString(),
    ),
]);
