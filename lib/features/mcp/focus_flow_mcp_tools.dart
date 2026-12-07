import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';

import '../../app/state/app_state.dart';
import '../../app/state/manual_backup.dart';
import '../../data/backup/backup_file_writer.dart';
import '../../data/database/focus_flow_database.dart';
import '../../data/repositories/sqlite_focus_session_repository.dart';
import '../../data/repositories/sqlite_note_repository.dart';
import '../../data/repositories/sqlite_plan_repository.dart';
import '../../data/repositories/sqlite_task_repository.dart';
import '../../data/repositories/sqlite_timer_group_repository.dart';
import '../../shared/models/plan_entry.dart';
import '../../shared/models/plan_focus_link.dart';
import '../../shared/models/plan_reminder.dart';
import '../../shared/models/quadrant.dart';
import '../../shared/models/task_timer_config.dart';
import '../date_events/r2/date_event.dart';
import '../date_events/r2/date_event_repository.dart';
import '../plans/r2/intake/commit_plan_draft.dart';
import '../plans/r2/intake/natural_plan_parser.dart';
import '../plans/r2/recurrence/completion_recurrence.dart';
import '../plans/r2/recurrence/recurrence_engine.dart';
import '../search/r2/app_search.dart';
import '../search/r2/search_index.dart';
import '../timer/application/timer_controller.dart';
import '../timer/domain/timer_mode.dart';
import 'local_task_mcp.dart';

export 'local_task_mcp.dart' show FocusFlowMcpTool;

part 'mcp_r2_product_tools.dart';

Future<LocalTaskMcp> startFocusFlowMcpBridge({
  required String token,
  required AppState appState,
  required TimerController timerController,
  required FocusFlowDatabase database,
  required SqliteTaskRepository tasks,
  required SqlitePlanRepository plans,
  required SqliteNoteRepository notes,
  required SqliteTimerGroupRepository groups,
  required SqliteFocusSessionRepository sessions,
  required Future<bool> Function(String title, String message) confirm,
  List<FocusFlowMcpTool> uiTools = const [],
  int listenPort = LocalTaskMcp.port,
  bool enableR2Search = false,
  Future<String?> Function()? chooseBackupFolder,
  DateTime Function() clock = DateTime.now,
}) {
  final app = appState;
  final timer = timerController;
  Future<bool> persisted(String table, String id) async =>
      (await database.db.query(
        table,
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      )).isNotEmpty;

  Future<List<String>> persistedBatchIds(String batchId) async {
    final pattern = RegExp('^plan_mcp_${batchId}_[1-9][0-9]*_[1-9][0-9]*\$');
    final rows = await database.db.query(
      'plans',
      columns: ['id'],
      where: 'id GLOB ?',
      whereArgs: ['plan_mcp_${batchId}_*'],
    );
    return rows
        .map((row) => row['id'] as String)
        .where(pattern.hasMatch)
        .toList();
  }

  Future<Map<String, Object?>> verifyPlan(String id) async {
    await plans.flush();
    final current = app.planById(id);
    // Repository load decodes the same SQLite schema as application startup.
    final stored = (await SqlitePlanRepository.load(database)).findById(id);
    if (current == null ||
        stored == null ||
        jsonEncode(stored.toJson()..remove('createdAt')) !=
            jsonEncode(current.toJson()..remove('createdAt'))) {
      throw const FormatException(
        'Calendar change not verified in the local database.',
      );
    }
    return _calendarJson(stored);
  }

  Map<String, Object?> state() => {
    'linkedPlanId': timer.state.planLink?.planId,
    'linkedPlanTitle': timer.state.planLink?.titleSnapshot,
    'mode': timer.mode.name,
    'status': timer.status.name,
    'phase': timer.state.phase.name,
    'displaySeconds': timer.displaySeconds,
    'targetSeconds': timer.state.targetSeconds,
    'countdownPresetMinutes': timer.countdownMinutes,
    'availableAdjustmentMinutes': [
      -5,
      -1,
      1,
      5,
    ].where(timer.canAdjustActiveDuration).toList(),
    'taskId': timer.state.taskId,
    'taskTitle': timer.state.taskTitle,
    'groupId': timer.groupRunId,
    'groupPosition': timer.groupRunPosition,
    'groupTotal': timer.groupRunTotal,
    'config': timer.config.toJson(),
  };

  Future<Object?> confirmedDelete(
    _Args a, {
    required String kind,
    required String? Function(String) nameOf,
    required bool Function(String) remove,
    required Future<void> Function() flush,
    required String table,
  }) async {
    final id = a.text('id');
    final title = nameOf(id);
    if (title == null) throw const FormatException('Record not found.');
    if (!await confirm(
      'Confirm $kind deletion',
      'Delete this $kind?\n$title',
    )) {
      return {'id': id, 'deleted': false, 'approved': false};
    }
    if (nameOf(id) != title || !remove(id)) {
      throw const FormatException('Record changed or no longer exists.');
    }
    await flush();
    if (await persisted(table, id)) {
      throw const FormatException(
        'Deletion was not verified in the local database.',
      );
    }
    return {'id': id, 'deleted': true, 'approved': true};
  }

  Future<Map<String, Object?>?> promotionReceipt(String planId) async {
    const table = 'r2_inbox_promotion_receipts';
    final schema = await database.db.query(
      'sqlite_master',
      columns: ['name'],
      where: 'type = ? AND name = ?',
      whereArgs: ['table', table],
      limit: 1,
    );
    if (schema.isEmpty) return null;
    final rows = await database.db.query(
      table,
      columns: ['note_id', 'undone', 'remove_original'],
      where: 'request_id = ? AND plan_id = ?',
      whereArgs: [planId, planId],
      limit: 1,
    );
    return rows.firstOrNull;
  }

  Future<String?> pickLocalBackupFolder() async {
    final selected = await FilePicker.pickDirectory(
      dialogTitle: '选择 FocusFlow 备份目录',
    );
    if (selected == null) return null;
    if (selected.scheme != 'file') {
      throw const FormatException('Choose a local backup folder.');
    }
    return selected.toFilePath(windows: true);
  }

  var backupExportPending = false;
  final tools = [
    if (enableR2Search && app.r2BackupAvailable)
      _tool(
        'export_focusflow_backup',
        'Export a verified portable FocusFlow backup. The local user must '
            'confirm and pick a destination folder; no filesystem path is '
            'accepted and no existing file is replaced.',
        {},
        [],
        (_) async {
          if (backupExportPending) {
            throw const FormatException('A backup request is already open.');
          }
          backupExportPending = true;
          try {
            if (!await confirm(
              '导出 FocusFlow 本地备份',
              'MCP 请求导出任务、计划、计时和其他可移植资料。'
                  '下一步请在本机选择目录；不会导出账号或认证信息，不覆盖已有文件。',
            )) {
              return {'exported': false, 'approved': false};
            }
            final folder =
                await (chooseBackupFolder ?? pickLocalBackupFolder)();
            if (folder == null) {
              return {'exported': false, 'approved': true, 'cancelled': true};
            }
            final payload = await ManualBackup.prepare(
              app,
              activeTimer: timer.exportPausedSnapshot(),
            );
            final receipt = await const BackupFileWriter()
                .writeNewInChosenWindowsDirectory(
                  folder,
                  payload.name,
                  payload.bytes,
                );
            return {
              'exported': true,
              'approved': true,
              'path': receipt.path,
              'bytes': receipt.bytes,
              'sha256': receipt.sha256,
            };
          } finally {
            backupExportPending = false;
          }
        },
      ),
    if (enableR2Search)
      _r2CompletionLifecycleTool(app: app, timer: timer, clock: clock),
    if (enableR2Search)
      _r2StartPlanFocusTool(
        app: app,
        timer: timer,
        confirm: confirm,
        timerState: state,
      ),
    if (enableR2Search)
      ..._r2SeriesTools(app: app, verifyPlan: verifyPlan, confirm: confirm),
    if (enableR2Search)
      ..._r2ReminderTools(app: app, clock: clock, verifyPlan: verifyPlan),
    if (enableR2Search)
      ..._r2DateEventTools(
        repo: R2DateEventRepository(database.db, syncV2: true),
        clock: clock,
        confirm: confirm,
      ),
    if (enableR2Search)
      ..._r2IntakeTools(app: app, clock: clock, verifyPlan: verifyPlan),
    if (enableR2Search)
      _tool(
        'search_focusflow',
        'Search the same plans, notes, timer items and groups, and date '
            'events that are available in the R2 desktop search dialog.',
        {
          'query': _str(200),
          'source': _enum(SearchSource.values.map((value) => value.name)),
          'status': _str(60),
          'category': _str(80),
          'includeArchived': _bool,
          'limit': _int(1, 60),
        },
        ['query'],
        (p) async {
          final query = p.text('query');
          // Punctuation-only input normalizes to empty and must not act as
          // an implicit enumeration command.
          if (SearchIndex.normalize(query).isEmpty) {
            throw const FormatException('Enter a search term.');
          }
          final source = p.optionalText('source', 40);
          final status = p.optionalText('status', 60)?.trim();
          final category = p.optionalText('category', 80)?.trim();
          final sources = SearchSource.values
              .where((value) => value.name == source)
              .toSet();
          if (source != null && sources.isEmpty ||
              status != null && status.isEmpty ||
              category != null && category.isEmpty) {
            throw const FormatException('Invalid search filter.');
          }
          final events = source == null || source == SearchSource.dateEvent.name
              ? await R2DateEventRepository(database.db).list(archived: null)
              : const <R2DateEvent>[];
          final results = buildFocusFlowSearchIndex(app, dateEvents: events)
              .query(
                SearchQuery(
                  query,
                  sources: sources,
                  statuses: status == null ? const {} : {status},
                  categories: category == null ? const {} : {category},
                  includeArchived: p.optionalBool('includeArchived') ?? true,
                  limit: p.integer('limit', 1, 60, defaultValue: 40),
                ),
              );
          return {
            'results': [
              for (final value in results)
                {
                  'source': value.target.source.name,
                  'id': value.target.id,
                  'seriesId': value.target.seriesId,
                  'occurrenceKey': value.target.occurrenceKey,
                  'title': value.title,
                  'status': value.status,
                  'category': value.category,
                  'archived': value.archived,
                  'notePreview': _snippet(value.notes),
                },
            ],
          };
        },
        readOnly: true,
      ),
    _tool(
      'update_task',
      'Edit title, tag, priority, timer configuration or completion of one task.',
      {
        'id': _str(),
        'title': _str(200),
        'tag': _str(60),
        'quadrant': _quadrants,
        'completed': _bool,
        'timerConfig': _timerConfig,
      },
      ['id'],
      (a) async {
        final id = a.text('id');
        final task = app.taskById(id);
        if (task == null) throw const FormatException('Task not found.');
        final title = a.optionalText('title', 200);
        if (title != null && title.trim().isEmpty) {
          throw const FormatException('Title cannot be blank.');
        }
        final q = a.priority();
        final tag = a.optionalText('tag', 60);
        final config = a.timerConfig(task.timerConfig);
        final completed = a.optionalBool('completed');
        app.updateTask(
          id,
          title: title,
          tag: tag,
          quadrant: q,
          timerConfig: config,
        );
        if (completed != null && task.isDone != completed) app.toggleTask(id);
        await tasks.flush();
        final updated = app.taskById(id)!;
        final stored = await database.db.query(
          'tasks',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (stored.isEmpty ||
            stored.first['title'] != updated.title ||
            stored.first['tag'] != updated.tag ||
            stored.first['quadrant'] != updated.quadrant.name ||
            stored.first['is_done'] != (updated.isDone ? 1 : 0)) {
          throw const FormatException('Task update was not verified.');
        }
        return updated.toJson();
      },
      idempotent: true,
    ),
    _tool(
      'duplicate_task',
      'Copy a task with its timer configuration.',
      {'id': _str()},
      ['id'],
      (a) async {
        final copied = app.duplicateTask(a.text('id'));
        if (copied == null) throw const FormatException('Task not found.');
        await tasks.flush();
        if (!await persisted('tasks', copied.id)) {
          throw const FormatException('Copy was not saved.');
        }
        return copied.toJson();
      },
    ),
    _tool(
      'delete_task',
      'Request confirmation in FocusFlow before deleting one task.',
      {'id': _str()},
      ['id'],
      (a) => confirmedDelete(
        a,
        kind: 'task',
        nameOf: (id) => app.taskById(id)?.title,
        remove: (id) {
          if (!app.deleteTask(id)) return false;
          timer.onTaskDeleted(id);
          return true;
        },
        flush: () async {
          await tasks.flush();
          await groups.flush();
          await timer.flush();
        },
        table: 'tasks',
      ),
      destructive: true,
    ),
    _tool(
      'list_calendar_entries',
      'List entries and projected daily occurrences in the inclusive-start, exclusive-end window. Use the returned occurrence id for per-day actions. Dates require timezone offset/Z.',
      {
        'start': _time,
        'end': _time,
        'limit': _int(1, 100),
        'batchId': _batch,
        'status': _statuses,
        'schedule': _schedules,
      },
      ['start', 'end'],
      (a) {
        final start = a.date('start');
        final end = a.date('end');
        if (!end.isAfter(start) ||
            end.difference(start) > const Duration(days: 730)) {
          throw const FormatException(
            'Range must be positive and at most 730 days.',
          );
        }
        final batchId = a.batchId(optional: true);
        final limit = a.integer('limit', 1, 100, defaultValue: 50);
        final status = a.planStatus();
        final schedule = a.planSchedule();
        final pattern = batchId == null
            ? null
            : RegExp('^plan_mcp_${batchId}_[1-9][0-9]*_[1-9][0-9]*\$');
        return {
          'entries': app
              .plansBetween(start, end)
              .where(
                (p) =>
                    (pattern == null || pattern.hasMatch(p.seriesId ?? p.id)) &&
                    (status == null || p.status == status) &&
                    (schedule == null || p.schedule == schedule),
              )
              .take(limit)
              .map(_calendarJson)
              .toList(),
        };
      },
      readOnly: true,
      idempotent: true,
    ),
    _tool(
      'create_calendar_entries',
      'Add 1–100 calendar entries with an idempotent caller-chosen batchId. A matching retry returns the original IDs; a mismatched retry is rejected. Returns only verified persisted IDs as saved.',
      {
        'batchId': _batch,
        'entries': {
          'type': 'array',
          'minItems': 1,
          'maxItems': 100,
          'items': _schema(_planFields, ['title', 'at']),
        },
      },
      ['batchId', 'entries'],
      (a) async {
        final batchId = a.batchId()!;
        final input = a.values['entries'];
        if (input is! List || input.isEmpty || input.length > 100) {
          throw const FormatException('Specify 1–100 calendar entries.');
        }
        final existingIds = await persistedBatchIds(batchId);
        if (existingIds.any(
          (id) => !id.startsWith('plan_mcp_${batchId}_${input.length}_'),
        )) {
          throw const FormatException(
            'Batch ID already belongs to a different-sized batch; no entries were changed.',
          );
        }
        final payload =
            <
              ({
                String id,
                String title,
                DateTime at,
                String note,
                Quadrant quadrant,
                PlanSchedule schedule,
                DateTime? deadline,
                bool deadlineHasTime,
              })
            >[];
        for (var i = 0; i < input.length; i++) {
          final raw = input[i];
          if (raw is! Map<String, dynamic>) {
            throw const FormatException('Each entry must be an object.');
          }
          final args = _Args(Map<String, Object?>.from(raw), _planFields, [
            'title',
            'at',
          ]);
          final title = args.text('title', 200);
          final at = args.date('at');
          final note = args.optionalText('note', 1000)?.trim() ?? '';
          final quadrant = args.priority() ?? Quadrant.importantNotUrgent;
          final deadlineSpec = args.optionalDeadline('deadline');
          final deadline = deadlineSpec?.at;
          final deadlineHasTime = deadlineSpec?.hasTime ?? false;
          final schedule =
              args.planSchedule() ??
              (deadline == null ? PlanSchedule.single : PlanSchedule.deadline);
          if ((schedule == PlanSchedule.deadline && deadline == null) ||
              (schedule == PlanSchedule.single && deadline != null)) {
            throw const FormatException(
              'Deadline schedule requires a hard deadline. A daily schedule may optionally have one.',
            );
          }
          if (deadlineSpec != null && deadlineSpec.effective.isBefore(at)) {
            throw const FormatException(
              'A new hard deadline cannot precede its scheduled time.',
            );
          }
          final id = 'plan_mcp_${batchId}_${input.length}_${i + 1}';
          final previous = app.planById(id);
          if (previous != null &&
              (previous.title != title ||
                  !previous.at.isAtSameMomentAs(at) ||
                  previous.note != note ||
                  previous.quadrant != quadrant ||
                  previous.schedule != schedule ||
                  !_sameInstant(previous.deadline, deadline) ||
                  previous.deadlineHasTime != deadlineHasTime)) {
            throw const FormatException(
              'Batch ID already belongs to different data; no entries were changed.',
            );
          }
          payload.add((
            id: id,
            title: title,
            at: at,
            note: note,
            quadrant: quadrant,
            schedule: schedule,
            deadline: deadline,
            deadlineHasTime: deadlineHasTime,
          ));
        }
        for (final p in payload) {
          if (app.planById(p.id) == null) {
            app.createPlan(
              id: p.id,
              title: p.title,
              at: p.at,
              note: p.note,
              quadrant: p.quadrant,
              schedule: p.schedule,
              deadline: p.deadline,
              deadlineHasTime: p.deadlineHasTime,
            );
          }
        }
        await plans.flush();
        final ids = <String>[];
        final missingIds = <String>[];
        final allIds = payload.map((p) => p.id).toList();
        final rows = await database.db.query(
          'plans',
          columns: ['id'],
          where: 'id IN (${List.filled(allIds.length, '?').join(',')})',
          whereArgs: allIds,
        );
        final saved = rows.map((row) => row['id']).toSet();
        for (final p in payload) {
          (saved.contains(p.id) ? ids : missingIds).add(p.id);
        }
        return {
          'batchId': batchId,
          'requested': payload.length,
          'savedCount': ids.length,
          'ids': ids,
          'missingIds': missingIds,
        };
      },
      idempotent: true,
    ),
    _tool(
      'delete_calendar_batch',
      'Remove only active entries from one exact MCP-created batch after local confirmation; archive recurring series and preserve their recorded history.',
      {'batchId': _batch},
      ['batchId'],
      (a) async {
        final batchId = a.batchId()!;
        Future<List<String>> activeBatchIds() async {
          final ids = await persistedBatchIds(batchId);
          final saved = await SqlitePlanRepository.load(database);
          return ids
              .where((id) => saved.findById(id)?.seriesArchived != true)
              .toList();
        }

        final ids = await activeBatchIds();
        if (ids.isEmpty) {
          return {'batchId': batchId, 'deletedCount': 0, 'approved': false};
        }
        final initial = {for (final id in ids) id: app.planById(id)};
        if (!await confirm(
          'Confirm calendar batch deletion',
          'Remove ${ids.length} calendar entries from MCP batch "$batchId"? Recurring series will be archived; completed and other recorded history will be kept. Other calendar entries will stay.',
        )) {
          return {'batchId': batchId, 'deletedCount': 0, 'approved': false};
        }
        final current = await activeBatchIds();
        if (current.length != ids.length ||
            !ids.every(current.contains) ||
            ids.any((id) => !identical(app.planById(id), initial[id]))) {
          throw const FormatException(
            'Batch changed after confirmation; no entries were deleted.',
          );
        }
        for (final id in ids) {
          if (app.planById(id) != initial[id]) continue;
          if (app.planSeriesById(id)?.id == id) {
            await app.deletePlanSeriesPreservingHistory(id);
          } else {
            app.deletePlan(id);
          }
        }
        await plans.flush();
        final saved = await SqlitePlanRepository.load(database);
        final archivedIds = ids
            .where((id) => saved.findById(id)?.seriesArchived == true)
            .toList();
        final removedIds = ids
            .where((id) => saved.findById(id) == null)
            .toList();
        final remainingIds = await activeBatchIds();
        return {
          'batchId': batchId,
          // Historical API field: total removals from active calendar views.
          'deletedCount': removedIds.length + archivedIds.length,
          'archivedCount': archivedIds.length,
          'permanentlyDeletedCount': removedIds.length,
          'archivedIds': archivedIds,
          'remainingIds': remainingIds,
          'approved': true,
        };
      },
      destructive: true,
    ),

    _tool(
      'get_calendar_entry',
      'Read one calendar record by its exact id; a projected daily occurrence can also be read before it is edited.',
      {'id': _str()},
      ['id'],
      (a) {
        final entry = app.planById(a.text('id'));
        if (entry == null) {
          throw const FormatException('Calendar entry not found.');
        }
        return _calendarJson(entry);
      },
      readOnly: true,
      idempotent: true,
    ),
    _tool(
      'update_calendar_entry',
      'Update one calendar record. For a daily repeat use the exact occurrence ID returned by list_calendar_entries to change only that day. Use the series ID deliberately to change defaults.',
      {'id': _str(), ..._planFields, 'completed': _bool, 'status': _statuses},
      ['id'],
      (a) async {
        final id = a.text('id');
        final current = app.planById(id);
        if (current == null) {
          throw const FormatException('Calendar entry not found.');
        }
        final title = a.optionalText('title', 200);
        if (title != null && title.trim().isEmpty) {
          throw const FormatException('Title cannot be blank.');
        }
        final at = a.values.containsKey('at') ? a.date('at') : null;
        final note = a.optionalText('note', 1000);
        final quadrant = a.priority();
        final schedule = a.planSchedule();
        final includesDeadline = a.values.containsKey('deadline');
        final deadlineSpec = a.optionalDeadline('deadline');
        final deadline = deadlineSpec?.at;
        final done = a.optionalBool('completed');
        final status = a.planStatus();
        if (status != null &&
            done != null &&
            status != (done ? PlanStatus.completed : PlanStatus.pending)) {
          throw const FormatException(
            'completed conflicts with explicit status.',
          );
        }
        final requestedStatus =
            status ??
            (done == null
                ? null
                : (done ? PlanStatus.completed : PlanStatus.pending));
        if (current.isOccurrence && schedule != null) {
          throw const FormatException(
            'Change recurrence schedule on the parent series, not one occurrence.',
          );
        }
        if (requestedStatus != null &&
            !current.isOccurrence &&
            (schedule ?? current.schedule) == PlanSchedule.daily) {
          throw const FormatException(
            'Select the occurrence ID from list_calendar_entries for a daily status change.',
          );
        }
        if (current.isOccurrence &&
            at != null &&
            current.day != DateTime(at.year, at.month, at.day)) {
          throw const FormatException(
            'Use reschedule_calendar_entry to move a daily occurrence to a different date.',
          );
        }
        final changesFields =
            title != null ||
            at != null ||
            note != null ||
            quadrant != null ||
            schedule != null ||
            includesDeadline;
        if (changesFields) {
          final updated = !includesDeadline
              ? app.updatePlan(
                  id,
                  title: title,
                  at: at,
                  note: note,
                  quadrant: quadrant,
                  schedule: schedule,
                )
              : app.updatePlan(
                  id,
                  title: title,
                  at: at,
                  note: note,
                  quadrant: quadrant,
                  schedule: schedule,
                  deadline: deadline,
                  deadlineHasTime: deadlineSpec?.hasTime,
                );
          if (!updated) {
            throw const FormatException('Calendar fields were not accepted.');
          }
        }
        final changesStatus =
            requestedStatus != null &&
            app.planById(id)?.status != requestedStatus;
        if (changesStatus && !app.setPlanStatus(id, requestedStatus)) {
          throw const FormatException('Calendar status was not accepted.');
        }
        return changesFields || changesStatus
            ? await verifyPlan(id)
            : _calendarJson(current);
      },
      idempotent: true,
    ),
    _tool(
      'set_calendar_status',
      'Mark an entry or a single returned daily occurrence pending, completed, or abandoned. Abandon is not deletion.',
      {'id': _str(), 'status': _statuses},
      ['id', 'status'],
      (a) async {
        final id = a.text('id');
        final current = app.planById(id);
        if (current == null &&
            a.text('status') == 'pending' &&
            await app.restoreSkippedPlanOccurrence(id)) {
          return verifyPlan(id);
        }
        if (current == null) {
          throw const FormatException('Calendar entry not found.');
        }
        final status = a.planStatus()!;
        if (!current.isOccurrence && current.schedule == PlanSchedule.daily) {
          throw const FormatException(
            'Select the occurrence ID from list_calendar_entries for a daily status change.',
          );
        }
        if (current.status == status) return _calendarJson(current);
        if (!app.setPlanStatus(id, status)) {
          throw const FormatException('Calendar status was not accepted.');
        }
        return await verifyPlan(id);
      },
      idempotent: true,
    ),

    _tool(
      'list_today_and_overdue',
      'Get pending entries separated into today, past without missed deadline, and past hard deadline.',
      {'date': _localDate, 'limit': _int(1, 100)},
      [],
      (a) {
        final now = clock().toLocal();
        final today = DateTime(now.year, now.month, now.day);
        final day = a.values.containsKey('date') ? a.localDate('date') : today;
        final end = DateTime(day.year, day.month, day.day + 1);
        final reference = day == today ? now : day;
        final all = app.pendingPlannerItems(day);
        final overdue = <Map<String, Object?>>[];
        final current = <Map<String, Object?>>[];
        final older = <Map<String, Object?>>[];
        for (final entry in all) {
          final at = entry.at.toLocal();
          final due = entry.effectiveDeadline?.toLocal();
          final scheduledToday = !at.isBefore(day) && at.isBefore(end);
          final dueToday =
              due != null && !due.isBefore(day) && due.isBefore(end);
          final deadlineElapsed = entry.isOverdueAt(reference);
          final bucket = deadlineElapsed
              ? overdue
              : scheduledToday || dueToday
              ? current
              : older;
          bucket.add({
            ..._calendarJson(entry),
            'scheduledToday': scheduledToday,
            'dueToday': dueToday,
            'deadlineElapsed': deadlineElapsed,
          });
        }
        final limit = a.integer('limit', 1, 100, defaultValue: 50);
        return {
          'date': _dayIso(day),
          'today': current.take(limit).toList(),
          'todayCount': current.length,
          'overdue': overdue.take(limit).toList(),
          'overdueCount': overdue.length,
          'older': older.take(limit).toList(),
          'olderCount': older.length,
        };
      },
      readOnly: true,
      idempotent: true,
    ),
    _tool(
      'reschedule_calendar_entry',
      'Move one pending entry or a specific daily occurrence to an explicit local date or tomorrow, keeping local time and hard deadline. If a daily destination has a same-series occurrence, no change is made unless onConflict is explicitly keep_both.',
      {
        'id': _str(),
        'date': _rescheduleDate,
        'onConflict': _enum(const ['keep_both']),
      },
      ['id', 'date'],
      (a) async {
        final id = a.text('id');
        final current = app.planById(id);
        if (current == null)
          throw const FormatException('Calendar entry not found.');
        if (current.status != PlanStatus.pending ||
            (!current.isOccurrence && current.schedule == PlanSchedule.daily)) {
          throw const FormatException(
            'Use a pending entry or the exact pending daily occurrence ID.',
          );
        }
        final now = clock().toLocal();
        final target = a.values['date'] == 'tomorrow'
            ? DateTime(now.year, now.month, now.day + 1)
            : a.localDate('date');
        final keepBoth =
            a.values.containsKey('onConflict') &&
            a.choice('onConflict', const ['keep_both']) == 'keep_both';
        if (current.day == target) {
          return {
            'moved': false,
            'reason': 'alreadyOnTarget',
            'targetDate': _dayIso(target),
            'entry': _calendarJson(current),
          };
        }
        Map<String, Object?> collision() => {
          'moved': false,
          'reason': 'conflict',
          'targetDate': _dayIso(target),
          'conflicts': app
              .planRescheduleConflicts(id, target)
              .map(_calendarJson)
              .toList(),
          'entry': _calendarJson(current),
          'allowedOnConflict': ['keep_both'],
        };
        if (!keepBoth && app.planRescheduleConflicts(id, target).isNotEmpty)
          return collision();
        try {
          if (!app.reschedulePlan(id, target, allowConflict: keepBoth)) {
            throw const FormatException('Could not reschedule the entry.');
          }
        } on StateError {
          return collision();
        }
        return {
          'moved': true,
          'targetDate': _dayIso(target),
          'entry': await verifyPlan(id),
        };
      },
    ),
    _tool(
      'skip_calendar_occurrence',
      'Exclude one recurring occurrence without marking it abandoned or changing the series.',
      {'id': _str()},
      ['id'],
      (a) async {
        final id = a.text('id');
        if (!await app.skipPlanOccurrence(id)) {
          throw const FormatException(
            'Could not skip the selected pending occurrence.',
          );
        }
        return {'id': id, 'skipped': true};
      },
      idempotent: true,
    ),

    _tool(
      'postpone_calendar_entry',
      'Manually postpone one pending calendar entry or daily occurrence by one local calendar day, keeping its local clock time. Does not modify any hard deadline or other daily occurrences. Each successful call postpones one more day.',
      {'id': _str()},
      ['id'],
      (a) async {
        final id = a.text('id');
        final current = app.planById(id);
        if (current == null) {
          throw const FormatException('Calendar entry not found.');
        }
        if (!app.postponePlan(id)) {
          throw const FormatException(
            'This entry cannot be postponed. Use a pending single/deadline entry or a specific pending daily occurrence.',
          );
        }
        return await verifyPlan(id);
      },
    ),

    _tool(
      'delete_calendar_entry',
      'Request on-screen confirmation before deleting a single/deadline entry or a fixed series while preserving history. To handle one occurrence, use its status or skip action.',
      {'id': _str()},
      ['id'],
      (a) async {
        final entry = app.planById(a.text('id'));
        if (entry == null) {
          throw const FormatException('Calendar entry not found.');
        }
        if (enableR2Search && app.planSeriesById(entry.id)?.id == entry.id) {
          final series = app.planSeriesById(entry.id);
          if (series == null || series.seriesArchived) {
            throw const FormatException('Active fixed series not found.');
          }
          if (!await confirm('确认删除重复系列', '删除系列并保留已记录历史？\n${series.title}')) {
            return {'id': entry.id, 'deleted': false, 'approved': false};
          }
          if (app.planSeriesById(entry.id) != series ||
              !await app.deletePlanSeriesPreservingHistory(entry.id) ||
              app.planSeriesById(entry.id)?.seriesArchived != true) {
            throw const FormatException(
              'Series changed or could not be saved.',
            );
          }
          return {'id': entry.id, 'deleted': true, 'approved': true};
        }
        if (entry.isOccurrence) {
          throw const FormatException(
            'To keep this occurrence as history, mark it abandoned. To permanently skip only it, use FocusFlow.',
          );
        }
        return confirmedDelete(
          a,
          kind: entry.schedule == PlanSchedule.daily
              ? 'entire daily series and its occurrences'
              : 'calendar entry',
          nameOf: (id) => app.planById(id)?.title,
          remove: app.deletePlan,
          flush: plans.flush,
          table: 'plans',
        );
      },
      destructive: true,
    ),
    _tool(
      'promote_note_to_calendar',
      'Schedule an inbox note; by default keep the original. Conversion with '
          'removeOriginal requires confirmation and uses the same atomic '
          'plan/inbox command as the R2 editor.',
      {'id': _str(), 'at': _time, 'title': _str(200), 'removeOriginal': _bool},
      ['id', 'at'],
      (a) async {
        final id = a.text('id');
        final at = a.date('at');
        final remove = a.optionalBool('removeOriginal') ?? false;
        final requestedTitle = a.optionalText('title', 200)?.trim();
        if (requestedTitle != null && requestedTitle.isEmpty) {
          throw const FormatException('Calendar title cannot be empty.');
        }
        final planId = 'plan_mcp_promoted_$id';
        Future<Map<String, Object?>?> appliedConversion() async {
          if (!remove || app.noteById(id) != null) return null;
          final entry = app.planById(planId);
          if (entry == null ||
              !entry.at.isAtSameMomentAs(at) ||
              requestedTitle != null && requestedTitle != entry.title) {
            return null;
          }
          final receipt = await promotionReceipt(planId);
          if (receipt?['note_id'] != id ||
              receipt?['remove_original'] != 1 ||
              receipt?['undone'] != 0)
            return null;
          return {
            'entry': await verifyPlan(planId),
            'originalRemoved': true,
            'approved': true,
            'replayed': true,
          };
        }

        final note = app.noteById(id);
        if (note == null) {
          return await appliedConversion() ??
              (throw const FormatException('Note not found.'));
        }
        final title = requestedTitle ?? note.content.trim();
        if (title.isEmpty || title.length > 200) {
          throw const FormatException(
            'Use a non-empty calendar title of at most 200 characters.',
          );
        }
        if (remove) {
          if (app.planById(planId) != null) {
            throw const FormatException(
              'A calendar copy already exists. No note or plan was changed.',
            );
          }
          if (!await confirm(
            'Confirm inbox conversion',
            'Schedule "$title" and remove its original inbox note?',
          )) {
            return {'approved': false, 'originalRemoved': false};
          }
          if (app.noteById(id) != note) {
            return await appliedConversion() ??
                (throw const FormatException(
                  'The inbox note changed; nothing was moved.',
                ));
          }
          final entry = await app.createPlanCommitted(
            id: planId,
            title: title,
            at: at,
            originatingNote: note,
          );
          if (entry == null) {
            return await appliedConversion() ??
                (throw const FormatException(
                  'Could not safely complete the conversion.',
                ));
          }
          return {
            'entry': await verifyPlan(entry.id),
            'originalRemoved': true,
            'approved': true,
          };
        }

        final existing = app.planById(planId);
        if (existing != null &&
            (existing.title != title || !existing.at.isAtSameMomentAs(at))) {
          throw const FormatException(
            'A linked entry already exists with different data. Edit it instead.',
          );
        }
        final entry =
            existing ??
            await app.createPlanCommitted(id: planId, title: title, at: at);
        if (entry == null) {
          throw const FormatException(
            'Could not verify the calendar copy; the inbox note was left alone.',
          );
        }
        return {
          'entry': await verifyPlan(entry.id),
          'originalRemoved': false,
          'approved': true,
        };
      },
      destructive: true,
      idempotent: true,
    ),
    _tool(
      'undo_inbox_promotion',
      'Restore the original inbox record and withdraw its unchanged calendar '
          'entry as one command. Requires confirmation in FocusFlow.',
      {'planId': _str(250)},
      ['planId'],
      (a) async {
        final id = a.text('planId', 250);
        final receipt = await promotionReceipt(id);
        if (receipt == null || receipt['remove_original'] != 1) {
          throw const FormatException('No matching inbox conversion.');
        }
        if (receipt['undone'] == 1) return {'undone': true, 'replayed': true};
        if (!await confirm(
          'Undo inbox conversion',
          'Restore the original note and withdraw its unchanged calendar entry?',
        )) {
          return {'undone': false, 'approved': false};
        }
        if (!await app.undoCommittedInboxPromotion(id)) {
          throw const FormatException(
            'The associated calendar entry or note changed. Nothing was undone.',
          );
        }
        return {'undone': true, 'approved': true};
      },
      destructive: true,
      idempotent: true,
    ),
    _tool(
      'list_focus_history',
      'Read focus history with the same all / last 7 days / last 30 days filters as the application.',
      {
        'period': _enum(const ['all', 'week', 'month']),
        'limit': _int(1, 100),
      },
      [],
      (a) {
        final period = a.values.containsKey('period')
            ? a.choice('period', const ['all', 'week', 'month'])
            : 'all';
        final from = switch (period) {
          'week' => DateTime(
            app.today.year,
            app.today.month,
            app.today.day - 6,
          ),
          'month' => DateTime(
            app.today.year,
            app.today.month,
            app.today.day - 29,
          ),
          _ => null,
        };
        return {
          'period': period,
          'sessions': app.stats.sessions
              .where(
                (s) => from == null || !s.startedAt.toLocal().isBefore(from),
              )
              .take(a.integer('limit', 1, 100, defaultValue: 20))
              .map((s) => s.toJson())
              .toList(),
        };
      },
      readOnly: true,
      idempotent: true,
    ),

    _tool(
      'list_notes',
      'List recent inbox notes.',
      {'limit': _int(1, 100)},
      [],
      (a) => {
        'notes': app.notes
            .take(a.integer('limit', 1, 100, defaultValue: 20))
            .map((n) => n.toJson())
            .toList(),
      },
      readOnly: true,
      idempotent: true,
    ),
    _tool(
      'create_note',
      'Save a note in the inbox.',
      {'content': _str(2000)},
      ['content'],
      (a) async {
        final content = a.text('content', 2000);
        final old = app.notes.map((n) => n.id).toSet();
        app.addNote(content);
        final created = app.notes.firstWhere((n) => !old.contains(n.id));
        await notes.flush();
        if (!await persisted('inbox_notes', created.id)) {
          throw const FormatException('Note was not saved.');
        }
        return created.toJson();
      },
    ),
    _tool(
      'delete_note',
      'Request confirmation in FocusFlow before deleting one inbox note.',
      {'id': _str()},
      ['id'],
      (a) => confirmedDelete(
        a,
        kind: 'inbox note',
        nameOf: (id) => _snippet(app.noteById(id)?.content),
        remove: (id) => app.removeNote(id) != null,
        flush: notes.flush,
        table: 'inbox_notes',
      ),
      destructive: true,
    ),
    _tool(
      'list_timer_groups',
      'List timer groups and their task order.',
      {'limit': _int(1, 100)},
      [],
      (a) => {
        'groups': app.timerGroups
            .take(a.integer('limit', 1, 100, defaultValue: 20))
            .map((g) => g.toJson())
            .toList(),
      },
      readOnly: true,
      idempotent: true,
    ),
    _tool(
      'create_timer_group',
      'Create a timer group with existing task IDs.',
      {'title': _str(200), 'taskIds': _taskIds},
      ['title'],
      (a) async {
        final title = a.text('title', 200);
        final ids = a.taskIds() ?? [];
        if (ids.any((id) => app.taskById(id) == null)) {
          throw const FormatException('Some task IDs do not exist.');
        }
        final old = app.timerGroups.map((g) => g.id).toSet();
        if (!app.addTimerGroup(title: title, taskIds: ids)) {
          throw const FormatException('Group was rejected.');
        }
        final created = app.timerGroups.firstWhere((g) => !old.contains(g.id));
        await groups.flush();
        if (!await persisted('timer_groups', created.id)) {
          throw const FormatException('Group was not saved.');
        }
        return created.toJson();
      },
    ),
    _tool(
      'update_timer_group',
      'Edit timer group title or replace its task order.',
      {'id': _str(), 'title': _str(200), 'taskIds': _taskIds},
      ['id'],
      (a) async {
        final id = a.text('id');
        final title = a.optionalText('title', 200);
        final ids = a.taskIds();
        if (ids != null && ids.any((id) => app.taskById(id) == null)) {
          throw const FormatException('Some task IDs do not exist.');
        }
        if (!app.updateTimerGroup(id, title: title, taskIds: ids)) {
          throw const FormatException('Group update was rejected.');
        }
        await groups.flush();
        return app.timerGroupById(id)!.toJson();
      },
      idempotent: true,
    ),
    _tool(
      'delete_timer_group',
      'Request confirmation in FocusFlow before deleting one timer group.',
      {'id': _str()},
      ['id'],
      (a) => confirmedDelete(
        a,
        kind: 'timer group',
        nameOf: (id) => app.timerGroupById(id)?.title,
        remove: app.deleteTimerGroup,
        flush: groups.flush,
        table: 'timer_groups',
      ),
      destructive: true,
    ),
    _tool(
      'get_focus_timer',
      'Read the current focus timer and group state.',
      {},
      [],
      (_) => state(),
      readOnly: true,
      idempotent: true,
    ),
    _tool(
      'control_focus_timer',
      'Operate the current focus timer. adjust_duration uses deltaMinutes (-5, -1, 1, 5) for the active phase only; each successful call applies once again.',
      {
        'action': _enum(_timerActions),
        'mode': _enum(TimerMode.values.map((m) => m.name)),
        'minutes': _int(1, 1440),
        'deltaMinutes': {
          'type': 'integer',
          'enum': [-5, -1, 1, 5],
        },
        'taskId': _str(),
        'groupId': _str(),
        'timerConfig': _timerConfig,
      },
      ['action'],
      (a) async {
        final action = a.choice('action', _timerActions);
        switch (action) {
          case 'start':
            timer.start();
          case 'pause':
            timer.pause();
          case 'resume':
            timer.resume();
          case 'finish':
            if (timer.mode == TimerMode.pomodoro &&
                timer.isLocked &&
                !await confirm(
                  'Confirm timer finish',
                  'Stop the current Pomodoro session?',
                )) {
              return {'approved': false, 'state': state()};
            }
            timer.finish();
          case 'reset':
            if (timer.isLocked &&
                !await confirm(
                  'Confirm timer reset',
                  'Reset the current focus timer?',
                )) {
              return {'approved': false, 'state': state()};
            }
            timer.reset();
          case 'set_mode':
            if (!timer.selectMode(
              TimerMode.values.byName(
                a.choice('mode', TimerMode.values.map((m) => m.name)),
              ),
            )) {
              throw const FormatException(
                'Cannot change mode while the timer is active.',
              );
            }
          case 'set_countdown':
            if (!timer.setCountdownMinutes(a.integer('minutes', 1, 1440))) {
              throw const FormatException(
                'Cannot change minutes while the timer is active.',
              );
            }
          case 'adjust_duration':
            final delta = a.integer('deltaMinutes', -5, 5);
            if (!timer.adjustActiveDuration(delta)) {
              throw const FormatException(
                'Use ±1 or ±5 on a running or paused countdown/Pomodoro phase. Remaining time must stay above zero.',
              );
            }
            break;
          case 'start_break':
            timer.startBreak();
          case 'start_next_round':
            timer.startNextRound();
          case 'reset_cycle':
            if (timer.isLocked &&
                !await confirm(
                  'Confirm cycle reset',
                  'Reset the current Pomodoro cycle?',
                )) {
              return {'approved': false, 'state': state()};
            }
            timer.resetPomodoroCycle();
          case 'start_task':
            final task = app.taskById(a.text('taskId'));
            if (task == null ||
                !timer.startForTask(
                  task,
                  a.timerConfig(task.timerConfig) ?? task.timerConfig,
                )) {
              throw const FormatException(
                'Task not found, or a timer is already active.',
              );
            }
          case 'start_group':
            final group = app.timerGroupById(a.text('groupId'));
            if (group == null ||
                !timer.startGroup(
                  id: group.id,
                  title: group.title,
                  tasks: app.tasksInGroup(group),
                )) {
              throw const FormatException(
                'Group not found, empty, or a timer is already active.',
              );
            }
          case 'stop_group':
            if (timer.hasGroupRun &&
                !await confirm(
                  'Confirm group stop',
                  'Stop the current timer group?',
                )) {
              return {'approved': false, 'state': state()};
            }
            timer.stopGroup();
        }
        await timer.flush();
        await sessions.flush();
        return state();
      },
      destructive: true,
    ),
    _tool(
      'get_focus_statistics',
      'Read focus time totals, streak, daily goals and recent sessions.',
      {'limit': _int(1, 100)},
      [],
      (a) {
        final stats = app.stats;
        return {
          'todaySeconds': stats.todaySeconds,
          'totalSeconds': stats.totalSeconds,
          'streakDays': stats.streakDays,
          'focusGoalMinutes': app.focusGoalMinutes,
          'recentSessions': stats.sessions
              .take(a.integer('limit', 1, 100, defaultValue: 20))
              .map((s) => s.toJson())
              .toList(),
        };
      },
      readOnly: true,
      idempotent: true,
    ),
    _tool(
      'set_focus_goal',
      'Set daily focus goal in minutes.',
      {
        'minutes': _int(
          AppState.minFocusGoalMinutes,
          AppState.maxFocusGoalMinutes,
        ),
      },
      ['minutes'],
      (a) {
        app.setFocusGoalMinutes(
          a.integer(
            'minutes',
            AppState.minFocusGoalMinutes,
            AppState.maxFocusGoalMinutes,
          ),
        );
        return {'focusGoalMinutes': app.focusGoalMinutes};
      },
      idempotent: true,
    ),
  ];

  return LocalTaskMcp.start(
    token: token,
    list: (includeCompleted, limit) => app.tasks
        .where((t) => includeCompleted || !t.isDone)
        .take(limit)
        .map((t) => t.toJson())
        .toList(),
    create: (title, tag) async {
      final id = app.addTask(title: title, tag: tag);
      if (id == null) throw const FormatException('Task was rejected.');
      await tasks.flush();
      if (!await persisted('tasks', id)) {
        throw const FormatException('Task was not saved.');
      }
      return id;
    },
    extraTools: [...tools, ...uiTools],
    listenPort: listenPort,
  );
}

FocusFlowMcpTool _tool(
  String name,
  String description,
  Map<String, Object?> properties,
  List<String> required,
  FutureOr<Object?> Function(_Args) call, {
  bool readOnly = false,
  bool destructive = false,
  bool idempotent = false,
}) => FocusFlowMcpTool(
  name: name,
  description: description,
  inputSchema: _schema(properties, required),
  call: (args) => call(_Args(args, properties, required)),
  readOnly: readOnly,
  destructive: destructive,
  idempotent: idempotent,
);

Map<String, Object?> _schema(
  Map<String, Object?> properties,
  List<String> required,
) => {
  'type': 'object',
  'additionalProperties': false,
  'properties': properties,
  if (required.isNotEmpty) 'required': required,
};

Map<String, Object?> _str([int length = 200]) => {
  'type': 'string',
  'maxLength': length,
};
Map<String, Object?> _int(int min, int max) => {
  'type': 'integer',
  'minimum': min,
  'maximum': max,
};
Map<String, Object?> _enum(Iterable<String> choices) => {
  'type': 'string',
  'enum': choices.toList(),
};
const _bool = {'type': 'boolean'};
const _batch = {'type': 'string', 'pattern': '^[A-Za-z0-9-]{1,40}\$'};
const _time = {
  'type': 'string',
  'format': 'date-time',
  'description': 'ISO-8601 date and time with Z or timezone offset.',
};
final _quadrants = _enum(Quadrant.values.map((q) => q.name));
Map<String, Object?> _calendarJson(PlanEntry entry) => {
  ...entry.toJson(),
  'status': entry.status.name,
  'schedule': entry.schedule.name,
  'deadline': entry.deadline?.toUtc().toIso8601String(),
  'deadlineHasTime': entry.deadlineHasTime,
  'effectiveDeadline': entry.effectiveDeadline?.toUtc().toIso8601String(),
  'seriesId': entry.seriesId,
  'occurrenceDay': entry.occurrenceDay == null
      ? null
      : PlanEntry.dayKey(entry.occurrenceDay!),
  'isOccurrence': entry.isOccurrence,
};

const _localDate = {
  'type': 'string',
  'pattern': r'^\d{4}-\d{2}-\d{2}$',
  'description': 'Calendar date in local device timezone.',
};
const _rescheduleDate = {
  'anyOf': [
    _localDate,
    {
      'type': 'string',
      'enum': ['tomorrow'],
    },
  ],
};
String _dayIso(DateTime value) =>
    value.toLocal().toIso8601String().split('T').first;

final _statuses = _enum(PlanStatus.values.map((s) => s.name));
final _schedules = _enum(PlanSchedule.values.map((s) => s.name));
bool _sameInstant(DateTime? a, DateTime? b) =>
    a == null ? b == null : b != null && a.isAtSameMomentAs(b);
final _planFields = {
  'schedule': _schedules,
  'deadline': {
    'anyOf': [
      _time,
      _localDate,
      {'type': 'null'},
    ],
    'description': 'Hard due date. Use YYYY-MM-DD for no due time, a timestamp with offset for exact due time, or null to clear an optional deadline.',
  },
  'title': _str(200),
  'at': _time,
  'note': _str(1000),
  'quadrant': _quadrants,
};
final _taskIds = {'type': 'array', 'maxItems': 100, 'items': _str()};
const _timerActions = [
  'start',
  'pause',
  'resume',
  'finish',
  'reset',
  'set_mode',
  'set_countdown',
  'adjust_duration',
  'start_break',
  'start_next_round',
  'reset_cycle',
  'start_task',
  'start_group',
  'stop_group',
];
final _timerFields = {
  'mode': _enum(TimerMode.values.map((m) => m.name)),
  'countdownMinutes': _int(1, 1440),
  'focusMinutes': _int(1, 180),
  'shortBreakMinutes': _int(1, 60),
  'longBreakMinutes': _int(1, 120),
  'longBreakInterval': _int(1, 12),
  'targetFocusRounds': _int(1, 20),
};
final _timerConfig = _schema(_timerFields, []);

String? _snippet(String? s) =>
    s == null || s.length <= 100 ? s : '${s.substring(0, 100)}…';

class _Args {
  _Args(this.values, Map<String, Object?> props, List<String> required) {
    if (values.keys.any((k) => !props.containsKey(k)) ||
        required.any((k) => !values.containsKey(k))) {
      throw const FormatException('Missing or unknown arguments.');
    }
  }
  final Map<String, Object?> values;
  String text(String k, [int max = 200]) {
    final s = optionalText(k, max)?.trim();
    if (s == null || s.isEmpty) {
      throw FormatException('Argument $k cannot be blank.');
    }
    return s;
  }

  String? optionalText(String k, int max) {
    if (!values.containsKey(k)) return null;
    final value = values[k];
    if (value is! String || value.length > max) {
      throw FormatException('Invalid text for $k.');
    }
    return value;
  }

  bool? optionalBool(String k) {
    if (!values.containsKey(k)) return null;
    final value = values[k];
    if (value is! bool) throw FormatException('Invalid boolean for $k.');
    return value;
  }

  int integer(String k, int min, int max, {int? defaultValue}) {
    final value = values.containsKey(k) ? values[k] : defaultValue;
    if (value is! int || value < min || value > max) {
      throw FormatException(
        'Argument $k must be an integer from $min to $max.',
      );
    }
    return value;
  }

  String choice(String k, Iterable<String> choices) {
    final value = values[k];
    if (value is! String || !choices.contains(value)) {
      throw FormatException('Invalid selection for $k.');
    }
    return value;
  }

  Quadrant? priority() => values.containsKey('quadrant')
      ? Quadrant.values.byName(
          choice('quadrant', Quadrant.values.map((q) => q.name)),
        )
      : null;
  PlanStatus? planStatus() => values.containsKey('status')
      ? PlanStatus.values.byName(
          choice('status', PlanStatus.values.map((s) => s.name)),
        )
      : null;
  PlanSchedule? planSchedule() => values.containsKey('schedule')
      ? PlanSchedule.values.byName(
          choice('schedule', PlanSchedule.values.map((s) => s.name)),
        )
      : null;

  String? batchId({bool optional = false}) {
    if (optional && !values.containsKey('batchId')) return null;
    final key = text('batchId', 40);
    if (!RegExp(r'^[A-Za-z0-9-]{1,40}$').hasMatch(key)) {
      throw const FormatException('Invalid batchId.');
    }
    return key;
  }

  ({DateTime at, bool hasTime, DateTime effective})? optionalDeadline(
    String k,
  ) {
    if (values[k] == null) return null;
    final raw = text(k, 36);
    if (raw.length == 10) {
      final day = localDate(k);
      return (
        at: day,
        hasTime: false,
        effective: DateTime(
          day.year,
          day.month,
          day.day + 1,
        ).subtract(const Duration(microseconds: 1)),
      );
    }
    final instant = date(k);
    return (at: instant, hasTime: true, effective: instant);
  }

  DateTime localDate(String k) {
    final raw = text(k, 10);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) {
      throw FormatException(
        'Argument $k requires a local date in YYYY-MM-DD format.',
      );
    }
    final date = PlanEntry.parseDayKey(raw);
    if (date == null)
      throw FormatException('Argument $k is not a valid local date.');
    return date;
  }

  DateTime date(String k) {
    final s = text(k, 36);
    final m = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d{1,6})?(Z|[+-](\d{2}):(\d{2}))$',
    ).firstMatch(s);
    if (m == null) {
      throw FormatException(
        'Argument $k requires an ISO-8601 timestamp with timezone.',
      );
    }
    final y = int.parse(m[1]!);
    final mo = int.parse(m[2]!);
    final d = int.parse(m[3]!);
    final day = DateTime.utc(y, mo, d);
    final at = DateTime.tryParse(s);
    if (at == null ||
        day.year != y ||
        day.month != mo ||
        day.day != d ||
        int.parse(m[4]!) > 23 ||
        int.parse(m[5]!) > 59 ||
        int.parse(m[6]!) > 59 ||
        int.parse(m[8] ?? '0') > 23 ||
        int.parse(m[9] ?? '0') > 59) {
      throw FormatException('Argument $k is not a valid timestamp.');
    }
    // SQLite stores millisecond precision and app displays local wall time.
    return DateTime.fromMillisecondsSinceEpoch(at.millisecondsSinceEpoch);
  }

  List<String>? taskIds() {
    if (!values.containsKey('taskIds')) return null;
    final ids = values['taskIds'];
    if (ids is! List ||
        ids.length > 100 ||
        ids.any(
          (id) => id is! String || id.trim().isEmpty || id.length > 200,
        )) {
      throw const FormatException('Invalid task ID list.');
    }
    return ids.cast<String>();
  }

  TaskTimerConfig? timerConfig(TaskTimerConfig current) {
    if (!values.containsKey('timerConfig')) return null;
    final raw = values['timerConfig'];
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('timerConfig must be an object.');
    }
    final a = _Args(Map<String, Object?>.from(raw), _timerFields, []);
    return TaskTimerConfig(
      mode: a.values.containsKey('mode')
          ? TimerMode.values.byName(
              a.choice('mode', TimerMode.values.map((m) => m.name)),
            )
          : current.mode,
      countdownMinutes: a.integer(
        'countdownMinutes',
        1,
        1440,
        defaultValue: current.countdownMinutes,
      ),
      focusMinutes: a.integer(
        'focusMinutes',
        1,
        180,
        defaultValue: current.focusMinutes,
      ),
      shortBreakMinutes: a.integer(
        'shortBreakMinutes',
        1,
        60,
        defaultValue: current.shortBreakMinutes,
      ),
      longBreakMinutes: a.integer(
        'longBreakMinutes',
        1,
        120,
        defaultValue: current.longBreakMinutes,
      ),
      longBreakInterval: a.integer(
        'longBreakInterval',
        1,
        12,
        defaultValue: current.longBreakInterval,
      ),
      targetFocusRounds: a.integer(
        'targetFocusRounds',
        1,
        20,
        defaultValue: current.targetFocusRounds,
      ),
    );
  }
}
