import '../../r2/intake/commit_plan_draft.dart';
import '../../r2/recurrence/completion_recurrence.dart';
import '../../r2/recurrence/recurrence_engine.dart';

import '../../../../app/r2_preview_profile.dart';

import 'package:material_ui/material_ui.dart';

import '../../r2/intake/natural_plan_parser.dart';
import '../../r2/intake/plan_intake_panel.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/state/app_scope.dart';
import '../../../../app/state/app_state.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/models/inbox_note.dart';
import '../../../../shared/models/plan_focus_link.dart';
import '../../../../shared/models/task_timer_config.dart';
import '../../../../app/navigation/main_shell.dart';
import '../../../../app/navigation/app_destination.dart';
import '../../../timer/application/timer_scope.dart';
import '../../../timer/domain/timer_mode.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/utils/feedback.dart';
import '../../../../shared/widgets/adaptive_editor_route.dart';
import 'plan_editor_sheet.dart';
import 'plan_quick_actions.dart';

class _R2IntakeSession {
  PlanIntakeDraft? draft;
  bool? smart;
  bool open = false;
}

final _r2IntakeSessions = Expando<_R2IntakeSession>('window plan intake');
final _r2NoteIntakeSessions = Expando<Map<String, _R2IntakeSession>>(
  'inbox promotion intake',
);

/// Same editor and guarded scheduling commands for Home and the planner.
class PlannerInteractions {
  const PlannerInteractions(this.context);

  static bool get r2IntakeEnabled => hasWindowsR2;

  final BuildContext context;
  bool get mounted => context.mounted;

  Future<bool> startPlanFocus(PlanEntry plan) async {
    final timer = TimerScope.maybeOf(context);
    final state = AppScope.of(context);
    if (timer == null || state.planById(plan.id)?.status != PlanStatus.pending)
      return false;
    var mode = TimerMode.countdown;
    var minutes = 25;
    final config = await showDialog<TaskTimerConfig>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('为这项计划开始专注'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(plan.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              DropdownButton<TimerMode>(
                value: mode,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(
                    value: TimerMode.stopwatch,
                    child: Text('正计时'),
                  ),
                  DropdownMenuItem(
                    value: TimerMode.countdown,
                    child: Text('倒计时'),
                  ),
                  DropdownMenuItem(
                    value: TimerMode.pomodoro,
                    child: Text('番茄钟'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) refresh(() => mode = value);
                },
              ),
              if (mode != TimerMode.stopwatch)
                DropdownButton<int>(
                  value: minutes,
                  items: [
                    for (final value in [15, 25, 45, 60])
                      DropdownMenuItem(value: value, child: Text('$value 分钟')),
                  ],
                  onChanged: (value) {
                    if (value != null) refresh(() => minutes = value);
                  },
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                dialog,
                TaskTimerConfig(
                  mode: mode,
                  countdownMinutes: minutes,
                  focusMinutes: minutes,
                ),
              ),
              child: const Text('开始'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || config == null) return false;
    if (timer.isLocked) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('已有计时正在进行'),
          content: const Text('先结束并保留这段有效专注，再启动这项计划。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('结算并切换'),
            ),
          ],
        ),
      );
      if (!mounted ||
          confirm != true ||
          state.planById(plan.id)?.status != PlanStatus.pending)
        return false;
      timer.stopGroup();
      timer.finish();
    }
    final current = state.planById(plan.id);
    if (current == null || current.status != PlanStatus.pending) return false;
    final started = timer.startForPlan(
      PlanFocusLink(planId: current.id, titleSnapshot: current.title),
      config,
    );
    if (started && mounted) MainShellScope.goTo(context, AppDestination.tasks);
    return started;
  }

  Future<bool> setStatus(PlanEntry plan, PlanStatus status) async {
    final timer = TimerScope.maybeOf(context);
    final linked =
        status == PlanStatus.completed &&
        timer?.isLocked == true &&
        timer?.state.planLink?.planId == plan.id;
    var finishAfterSave = false;
    if (linked) {
      final choice = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('这个计划还在计时'),
          content: const Text('你可以结束并记录本次专注，也可以完成计划后继续计时。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('完成并继续计时'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('结束并完成'),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return false;
      finishAfterSave = choice;
    }
    final state = AppScope.of(context);
    if (plan.chainOrdinal != null) {
      final changed = await _setChainStatus(plan, status);
      if (changed &&
          finishAfterSave &&
          timer?.state.planLink?.planId == plan.id) {
        timer?.stopGroup();
        timer?.finish();
      }
      return changed;
    }
    if (!state.setPlanStatus(plan.id, status)) return false;
    if (finishAfterSave && timer?.state.planLink?.planId == plan.id) {
      timer?.stopGroup();
      timer?.finish();
    }
    final prefix = plan.isOccurrence ? '本次' : '';
    showAppToast(context, switch (status) {
      PlanStatus.pending => '$prefix已恢复为未完成',
      PlanStatus.completed => '$prefix已标记完成',
      PlanStatus.abandoned => '$prefix已放弃，仍可恢复',
    });
    return true;
  }

  Future<bool> _setChainStatus(PlanEntry plan, PlanStatus status) async {
    final state = AppScope.of(context);
    final action = switch (status) {
      PlanStatus.pending => CompletionAction.restore,
      PlanStatus.completed => CompletionAction.complete,
      PlanStatus.abandoned => CompletionAction.abandon,
    };
    try {
      var effect = await state.changeCompletionOccurrence(plan.id, action);
      if (!mounted) return false;
      if (effect == CompletionEffect.requiresAbandonChoice) {
        final choice = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('放弃本次后怎么办？'),
            content: const Text('已产生的历史不会被删除。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('结束重复'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('选下一次日期'),
              ),
            ],
          ),
        );
        if (!mounted || choice == null) return false;
        DateTime? next;
        if (!choice) {
          final today = DateUtils.dateOnly(DateTime.now());
          next = await showDatePicker(
            context: context,
            initialDate: DateTime(today.year, today.month, today.day + 1),
            firstDate: today,
            lastDate: DateTime(today.year + 10, 12, 31),
          );
          if (!mounted || next == null) return false;
        }
        effect = await state.changeCompletionOccurrence(
          plan.id,
          action,
          nextDay: next,
          stopOnAbandon: choice,
        );
        if (!mounted) return false;
      }
      if (effect == CompletionEffect.historyConflict &&
          action == CompletionAction.restore) {
        final choice = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('后继任务已有记录'),
            content: const Text('不会撤掉已记录的后继。可保留现状，或将本次另存为一条独立待办，不影响现有重复。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('保留现状'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('另存待办'),
              ),
            ],
          ),
        );
        if (!mounted || choice != true) return false;
        effect = await state.changeCompletionOccurrence(
          plan.id,
          action,
          restoreIndependent: true,
        );
        if (!mounted) return false;
      }
      final message = switch (effect) {
        CompletionEffect.generate => '已保存本次状态，并安排下一次。',
        CompletionEffect.end || CompletionEffect.stop => '已保存本次状态，重复已结束。',
        CompletionEffect.restoreAndWithdraw => '已恢复本次，并撤回未修改的后继。',
        CompletionEffect.restore => '已恢复为待办，历史记录未删除。',
        CompletionEffect.historyConflict => '任务已变化，未覆盖记录。',
        _ => '未能更新这次任务。',
      };
      showAppToast(context, message);
      return effect != CompletionEffect.historyConflict &&
          effect != CompletionEffect.invalid;
    } catch (_) {
      if (mounted) showAppToast(context, '写入失败，原有任务未修改。');
      return false;
    }
  }

  Future<bool> _skip(PlanEntry plan, AppState state) =>
      skipPlannerOccurrenceWithUndo(context, state, plan.id);

  Future<bool> reschedule(PlanEntry plan, DateTime date) async {
    final state = AppScope.of(context);
    final current = state.planById(plan.id);
    if (current == null || current.status != PlanStatus.pending) return false;
    final original = current.at.toLocal();
    final target = DateTime(
      date.year,
      date.month,
      date.day,
      original.hour,
      original.minute,
    );
    final choice = await showPlannerRescheduleChoice(
      context,
      plan: current,
      target: target,
      conflicts: state.planRescheduleConflicts(current.id, target),
    );
    if (!mounted || choice == PlanRescheduleChoice.cancel) return false;
    if (choice == PlanRescheduleChoice.skipOccurrence) {
      return _skip(current, state);
    }
    return movePlannerOccurrenceWithUndo(
      context, state, plan: current, target: target,
      allowConflict: choice == PlanRescheduleChoice.keepBoth,
    );
  }

  Future<void> openInboxPromotion(InboxNote note) async {
    final state = AppScope.of(context);
    await _openR2Intake(state, state.today, null, originatingNote: note);
  }

  Future<bool> _openR2Intake(
    AppState state,
    DateTime day,
    DateTime? initialAt, {
    InboxNote? originatingNote,
  }) async {
    final drafts = _r2NoteIntakeSessions[state] ??=
        <String, _R2IntakeSession>{};
    if (originatingNote != null &&
        drafts.length >= 16 &&
        !drafts.containsKey(originatingNote.id)) {
      drafts.remove(drafts.keys.first);
    }
    final session = originatingNote == null
        ? (_r2IntakeSessions[state] ??= _R2IntakeSession())
        : drafts.putIfAbsent(originatingNote.id, _R2IntakeSession.new);
    if (session.open || !mounted) return true;
    session.open = true;
    final toLocal = (initialAt ?? day).toLocal();
    const date = PlanIntakeField.scheduleDate;
    const time = PlanIntakeField.scheduleTime;
    try {
      await showAdaptiveEditor<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (sheetContext) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
            child: PlanIntakePanel(
              now: DateTime.now(),
              modalTitle: originatingNote == null ? '新建计划' : '转为计划',
              onCancel: () => Navigator.of(sheetContext).maybePop(),
              initialText: originatingNote?.content ?? '',
              initialDraft: session.draft,
              initiallySmart: session.smart,
              context: {
                date: DateTime(toLocal.year, toLocal.month, toLocal.day),
                if (initialAt != null) time: toLocal.hour * 60 + toLocal.minute,
              },
              onDraftChanged: (draft) => session.draft = draft,
              onModeChanged: (smart) => session.smart = smart,
              onInbox: originatingNote == null
                  ? (raw) async {
                      final ok = await state.saveRawIntakeToInbox(raw);
                      if (ok) session.smart = null;
                      if (ok && mounted) showAppToast(context, '原文已保存到收集箱');
                      return ok;
                    }
                  : null,
              onCommit: (draft) async {
                try {
                  final committed = await commitR2PlanDraft(
                    state,
                    draft,
                    originatingNote: originatingNote,
                  );
                  if (committed == null) {
                    if (mounted) showAppToast(context, '安排时间或重复结束条件不合法，草稿已保留。');
                    return false;
                  }
                  if (originatingNote != null) {
                    drafts.remove(originatingNote.id);
                    if (sheetContext.mounted &&
                        ModalRoute.of(sheetContext)?.isCurrent == true) {
                      Navigator.of(sheetContext).pop();
                    }
                    if (mounted) {
                      showAppToast(
                        context,
                        '已转为计划',
                        actionLabel: '撤销',
                        onAction: () async {
                          try {
                            if (!await state.undoCommittedInboxPromotion(
                                  committed.id,
                                ) &&
                                mounted) {
                              showAppToast(context, '计划或笔记已有改动，已保留现有内容。');
                            }
                          } catch (_) {
                            if (mounted) showAppToast(context, '撤销未保存，原内容未改动。');
                          }
                        },
                      );
                    }
                    return true;
                  }
                  session.smart = null;
                  if (mounted)
                    showAppToast(
                      context,
                      committed.effectiveReminderRules.isEmpty
                          ? '计划已保存'
                          : '计划及提醒已保存；需保持 FocusFlow 运行。',
                    );
                  return true;
                } catch (_) {
                  return false;
                }
              },
            ),
          ),
        ),
      );
    } finally {
      session.open = false;
    }
    return true;
  }

  Future<void> openSeriesEditor(PlanEntry instance) async {
    final state = AppScope.of(context);
    final series = state.planSeriesById(instance.id);
    if (series == null) return;
    if (series.seriesArchived) return;
    final draft = instance.chainOrdinal == null
        ? state.fixedSeriesDraft(instance)
        : state.completionSeriesDraft(instance);
    final choice = await showDialog<int>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('修改重复范围'),
        content: const Text('本次及以后建立新的规则生效点；修改全系列影响模板，已有历史与单次例外仍保留。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.of(dialog).pop(2), child: const Text('停止未来重复')),
          TextButton(onPressed: () => Navigator.of(dialog).pop(3), child: const Text('删除系列')),
          TextButton(onPressed: () => Navigator.of(dialog).pop(0), child: const Text('全系列')),
          if (draft != null)
            FilledButton(onPressed: () => Navigator.of(dialog).pop(1), child: const Text('本次及以后')),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice >= 2) {
      await confirmCloseSeries(instance, archive: choice == 3);
      return;
    }
    final fromHere = choice == 1 && draft != null;
    await openEditor(
      (fromHere ? draft! : series).at,
      plan: fromHere ? draft : series,
      editSeries: true,
      revisionRoot: fromHere ? series : null,
      effectiveFrom: fromHere ? instance.occurrenceDay : null,
      completionRevision: fromHere && instance.chainOrdinal != null ? instance : null,
    );
  }

  Future<void> confirmCloseSeries(PlanEntry instance, {required bool archive}) async {
    final state = AppScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(archive ? '删除重复系列？' : '停止未来重复？'),
        content: Text(archive
            ? '移除这个重复系列及未执行安排，已记录的结果和专注历史仍会保留。'
            : '从本次原始安排日期起停止生成，之前的安排和已记录历史仍会保留。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(archive ? '删除系列' : '停止重复')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final applied = archive
        ? await state.deletePlanSeriesPreservingHistory(instance.id)
        : await state.stopPlanSeries(instance.id, effectiveFrom: instance.occurrenceDay);
    if (mounted) showAppToast(context, applied
        ? (archive ? '重复系列已删除，历史已保留' : '未来重复已停止')
        : '系列已变化或处理失败，请刷新后重试');
  }
  Future<void> openEditor(
    DateTime day, {
    PlanEntry? plan,
    DateTime? initialAt,
    bool editSeries = false,
    PlanEntry? revisionRoot,
    DateTime? effectiveFrom,
    PlanEntry? completionRevision,
  }) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    if (plan == null &&
        r2IntakeEnabled &&
        await _openR2Intake(state, day, initialAt)) {
      return;
    }

    Future<bool> changeStatus(PlanStatus status) async =>
        plan != null && await setStatus(plan, status);

    Future<bool> postpone() async {
      if (plan == null || !mounted) return false;
      final today = state.today;
      return reschedule(plan, DateTime(today.year, today.month, today.day + 1));
    }

    void openSeries() {
      if (plan == null || !mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openSeriesEditor(plan);
      });
    }

    await showAdaptiveEditor<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        return PlanEditorSheet(
          initialDay: day,
          initialPlan: plan,
          initialAt: initialAt,
          editSeries: editSeries,
          editSeriesFuture: effectiveFrom != null,
          manageReminders: r2IntakeEnabled,
          tryCreate: plan == null
              ? (result) {
                  final added = state.addPlan(
                    title: result.title,
                    at: result.at,
                    note: result.note,
                    quadrant: result.quadrant,
                    schedule: result.schedule,
                    deadline: result.deadline,
                    deadlineHasTime: result.deadlineHasTime,
                  );
                  if (!added) return false;
                  if (mounted) showAppToast(context, copy.planAddedToast);
                  return true;
                }
              : null,
          onSubmit: (_) {},
          tryUpdate: plan == null
              ? null
              : (result) async {
                  if (!editSeries && plan.at.toLocal() != result.at.toLocal()) {
                    if (!mounted) return false;
                    final choice = await showPlannerRescheduleChoice(
                      context,
                      // Evaluate the deadline chosen in this edit, rather than a stale value.
                      plan: plan.copyWith(
                        deadline: plan.isOccurrence
                            ? plan.deadline
                            : result.deadline,
                        deadlineHasTime: plan.isOccurrence
                            ? plan.deadlineHasTime
                            : result.deadlineHasTime,
                      ),
                      target: result.at,
                      conflicts: state.planRescheduleConflicts(
                        plan.id,
                        result.at,
                      ),
                      keepOriginalTime: false,
                    );
                    if (!mounted || choice == PlanRescheduleChoice.cancel)
                      return false;
                    if (choice == PlanRescheduleChoice.skipOccurrence) {
                      return _skip(plan, state);
                    }
                  }
                  final bool changed;
                  if (revisionRoot != null && completionRevision != null) {
                    changed = await state.saveCompletionSeriesRevision(
                      expectedSeries: revisionRoot,
                      expectedOccurrence: completionRevision,
                      rule: result.recurrence ??
                          RecurrenceRule.decode(plan.recurrenceSpec!),
                      at: result.at,
                      title: result.title,
                      note: result.note,
                      quadrant: result.quadrant,
                      deadline: result.deadline,
                      deadlineHasTime: result.deadlineHasTime,
                      reminderRules: result.reminderRules,
                    );
                  } else if (revisionRoot != null && effectiveFrom != null) {
                    final encoded = plan.recurrenceSpec;
                    changed = await state.saveFixedSeriesRevision(
                      expectedSeries: revisionRoot,
                      effectiveFrom: effectiveFrom,
                      rule: result.recurrence ?? (encoded == null
                          ? RecurrenceRule(frequency: RecurrenceFrequency.daily)
                          : RecurrenceRule.decode(encoded)),
                      at: result.at,
                      title: result.title,
                      note: result.note,
                      quadrant: result.quadrant,
                      deadline: result.deadline,
                      deadlineHasTime: result.deadlineHasTime,
                      reminderRules: result.reminderRules,
                    );
                  } else {
                  changed = await state.savePlanEditCommitted(
                    expectedPlan: plan,
                    editSeries: editSeries,
                    title: result.title,
                    at: result.at,
                    note: result.note,
                    quadrant: result.quadrant,
                    schedule: result.schedule,
                    deadline: result.deadline,
                    deadlineHasTime: result.deadlineHasTime,
                    reminderRules: result.reminderRules,
                    recurrence: result.recurrence,
                  );
                  }
                  if (mounted) {
                    showAppToast(
                      context,
                      changed ? copy.planEditedToast : '未能保存计划，编辑内容已保留。',
                    );
                  }
                  return changed;
                },
          onDelete: plan == null || editSeries || plan.chainOrdinal != null
              ? null
              : () => confirmDelete(plan),
          onFocusStart: plan == null || editSeries || !r2IntakeEnabled
              ? null
              : () => startPlanFocus(plan),
          onStatus: plan == null || editSeries ? null : changeStatus,
          onPostpone: plan == null || editSeries ? null : postpone,
          onEditSeries: plan?.isOccurrence == true && !editSeries
              ? openSeries
              : null,
        );
      },
    );
  }

  Future<void> confirmDelete(PlanEntry plan) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(plan.isOccurrence ? '删除本次安排？' : copy.planDeleteTitle),
          content: Text(
            plan.isOccurrence ? '只删除这一次，后续每天的计划仍会保留。' : copy.planDeleteMessage,
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(copy.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(copy.delete),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) {
      return;
    }
    if (state.deletePlan(plan.id)) {
      showAppToast(context, copy.planDeletedToast);
    }
  }
}
