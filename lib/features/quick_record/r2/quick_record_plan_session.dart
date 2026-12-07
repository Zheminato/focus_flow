import '../../../app/state/app_state.dart';
import '../../../shared/models/plan_reminder.dart';
import '../../../shared/models/quadrant.dart';
import '../../plans/r2/intake/plan_reminder_dialog.dart';
import '../../plans/r2/recurrence/recurrence_engine.dart';
import '../../plans/r2/intake/commit_plan_draft.dart';
import '../../plans/r2/intake/natural_plan_parser.dart';
import '../../reminders/r2/reminder_defaults.dart';

class QuickRecordHandoff {
  QuickRecordHandoff({
    required this.draft,
    required this.now,
    required this.smart,
    required this.unacceptedSchedule,
  });
  PlanIntakeDraft draft;
  final DateTime now;
  bool smart;
  final String? unacceptedSchedule;
}

/// Explicitly review one draft before writing. Keep the exact interpretation
/// rather than recounting relative dates on confirmation across midnight.
class QuickRecordPlanSession {
  QuickRecordPlanSession(this.state, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

  final AppState state;
  final DateTime Function() clock;
  PlanIntakeDraft? _draft;
  DateTime? _draftNow;
  QuickRecordHandoff? _handoff;
  (String, String, String, bool, Quadrant?)? _handoffInput;
  (String, String, String, bool, Quadrant?)? _input;
  int? _draftRevision;
  int _requestEpoch = 0;

  void clear() {
    _requestEpoch++;
    _draft = null;
    _draftRevision = null;
    _draftNow = null;
    _handoff = null;
    _handoffInput = null;
    _input = null;
  }

  Future<Map<String, Object>> handle({
    required String mode,
    required String raw,
    required String schedule,
    required bool confirmed,
    bool useDefaultReminder = true,
    int revision = 0,
    Quadrant? quadrant,
  }) async {
    final input = (mode, raw, schedule, useDefaultReminder, quadrant);
    if (confirmed) {
      final reviewed = _input == input && _draftRevision == revision
          ? _draft
          : null;
      if (reviewed == null) {
        return {'ok': false, 'message': '草稿有变动，请重新预览。'};
      }
      clear();
      try {
        if (await commitR2PlanDraft(state, reviewed) != null) {
          return {'ok': true};
        }
      } catch (_) {
        // Native editor must retain raw input on any failure.
      }
      return {'ok': false, 'message': '未保存，请重新预览。草稿仍在。'};
    }
    final request = ++_requestEpoch;
    _draft = null;
    _draftNow = null;
    _draftRevision = null;
    _input = null;
    if (raw.trim().isEmpty || raw.length > 16000) {
      return {'ok': false, 'message': '请输入非空且不超过 16000 字的内容。'};
    }
    final now = clock();
    const parser = NaturalPlanParser();
    PlanIntakeDraft draft;
    final manual = <PlanIntakeField, Object>{
      if (quadrant != null) PlanIntakeField.quadrant: quadrant,
    };
    if (mode == 'plan-manual' || schedule.trim().isNotEmpty) {
      final date = _parseExplicitTime(schedule);
      if (date == null) {
        return {'ok': false, 'message': '安排日期或时刻无效，请填写 YYYY-MM-DD HH:mm。'};
      }
      manual[PlanIntakeField.scheduleDate] = DateTime(
        date.year,
        date.month,
        date.day,
      );
      manual[PlanIntakeField.scheduleTime] = date.hour * 60 + date.minute;
    }
    if (mode == 'plan-manual') {
      manual[PlanIntakeField.title] = raw.trim();
      draft = parser
          .parse('', now: now, manual: manual)
          .withLiteralRawText(raw);
    } else if (mode == 'plan') {
      draft = parser.parse(raw, now: now, manual: manual);
    } else {
      return {'ok': false, 'message': '未知录入模式，草稿仍在。'};
    }
    if (!draft.canSubmit) {
      final issue =
          draft.issues.where((issue) => issue.blocking).firstOrNull?.message ??
          '请补全明确的标题、安排日期和时刻，或切换到记事保留原文。';
      final choices = draft.legalStartDates;
      final clockMinutes = draft.value<int>(PlanIntakeField.scheduleTime);
      String choice(DateTime d) => clockMinutes == null
          ? _date(d)
          : _dateTime(
              DateTime(
                d.year,
                d.month,
                d.day,
                clockMinutes ~/ 60,
                clockMinutes % 60,
              ),
            );
      return {
        'ok': false,
        'message': [
          issue,
          if (choices.isNotEmpty)
            '请在安排日期栏确认一个候选：'
                '${choices.map(choice).join("、")}',
        ].join('\r\n'),
      };
    }
    if (draft.allowsDefaultReminder) {
      draft = draft.withDefaultReminder(
        useDefaultReminder ? await R2ReminderDefaults.read() : null,
      );
    }
    final at = _formatTime(
      draft,
      PlanIntakeField.scheduleDate,
      PlanIntakeField.scheduleTime,
    );
    final deadline = _formatTime(
      draft,
      PlanIntakeField.deadlineDate,
      PlanIntakeField.deadlineTime,
    );
    final lead = draft.value<int>(PlanIntakeField.reminderMinutes);
    final rule = draft.recurrenceRule;
    final reminder = draft.defaultReminderMinutes;
    final summary = [
      '安排 $at',
      if (quadrant != null) '象限：${quadrant.label}',
      if (deadline != null) '截止 $deadline',
      if (rule != null) '重复：${_recurrence(rule)}',
      if (lead != null) '提醒：${planReminderLabel(PlanReminder.scheduled(lead))}',
      for (final extra in draft.additionalReminders)
        '提醒：${planReminderLabel(extra)}',
      if (reminder != null)
        '默认提醒：${planReminderLabel(PlanReminder.scheduled(reminder))}',
      '任务名称：${draft.title}',
    ].join('\r\n');
    if (request != _requestEpoch) return {'ok': false};
    _draft = draft;
    _draftRevision = revision;
    _draftNow = now;
    _input = input;
    return {'ok': false, 'preview': true, 'message': summary};
  }

  QuickRecordHandoff? handoff({
    required String mode,
    required String raw,
    required String schedule,
    required bool useDefaultReminder,
    Quadrant? quadrant,
  }) {
    if ((mode != 'plan' && mode != 'plan-manual') || raw.length > 16000) {
      return null;
    }
    final input = (mode, raw, schedule, useDefaultReminder, quadrant);
    if (_handoffInput == input && _handoff != null) return _handoff;
    final reviewed = _input == input ? _draft : null;
    final now = reviewed != null ? _draftNow! : clock();
    final smart = mode == 'plan';
    final at = _parseExplicitTime(schedule);
    final when = at;
    final manual = <PlanIntakeField, Object>{
      if (quadrant != null) PlanIntakeField.quadrant: quadrant,
      if (when != null) ...{
        PlanIntakeField.scheduleDate: DateTime(when.year, when.month, when.day),
        PlanIntakeField.scheduleTime: when.hour * 60 + when.minute,
      },
      if (!smart && raw.trim().isNotEmpty) PlanIntakeField.title: raw.trim(),
    };
    var draft = const NaturalPlanParser().parse(
      smart ? raw : '',
      now: now,
      manual: manual,
    );
    if (!smart) draft = draft.withLiteralRawText(raw);
    if (!useDefaultReminder) draft = draft.withDefaultReminder(null);
    _handoffInput = input;
    return _handoff = QuickRecordHandoff(
      draft: reviewed ?? draft,
      now: now,
      smart: smart,
      unacceptedSchedule: at == null && schedule.trim().isNotEmpty
          ? schedule
          : null,
    );
  }

  static DateTime? _parseExplicitTime(String raw) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})\s+(\d{2}):(\d{2})$')
        .firstMatch(raw.trim());
    if (m == null) return null;
    final [year, month, day, hour, minute] = [
      for (var i = 1; i <= 5; i++) int.parse(m.group(i)!),
    ];
    final date = DateTime(year, month, day, hour, minute);
    return year > 0 &&
            date.year == year &&
            date.month == month &&
            date.day == day &&
            date.hour == hour &&
            date.minute == minute
        ? date
        : null;
  }

  static String _dateTime(DateTime at) =>
      '${_date(at)} ${_pad(at.hour)}:${_pad(at.minute)}';
  static String _pad(int n) => n.toString().padLeft(2, '0');
  static String _date(DateTime at) =>
      '${at.year.toString().padLeft(4, '0')}-${_pad(at.month)}-${_pad(at.day)}';

  static String _recurrence(RecurrenceRule rule) {
    final interval = rule.interval;
    String weekDay(int n) =>
        '周${const ['一', '二', '三', '四', '五', '六', '日'][n - 1]}';
    String cadence(String unit) =>
        interval == 1 ? '每$unit' : '每隔 $interval $unit';
    final weekdays = rule.weekdays.toList()..sort();
    final details = switch (rule.frequency) {
      RecurrenceFrequency.daily => cadence('天'),
      RecurrenceFrequency.workdays => '每个工作日',
      RecurrenceFrequency.weekly =>
        '${cadence("周")}${weekdays.isEmpty ? "" : " ${weekdays.map(weekDay).join("、")}"}',
      RecurrenceFrequency.monthly =>
        '${cadence("月")}${switch (rule.monthlyPattern) {
          MonthlyPattern.day => " ${rule.dayOfMonth} 日",
          MonthlyPattern.lastDay => "最后一天",
          MonthlyPattern.nthWeekday => rule.nth == -1 ? "最后一个${weekDay(rule.weekday!)}" : "第 ${rule.nth} 个${weekDay(rule.weekday!)}",
        }}',
      RecurrenceFrequency.yearly =>
        '${cadence("年")} ${rule.monthOfYear} 月 ${rule.dayOfMonth} 日',
      RecurrenceFrequency.afterCompletion => '完成后间隔 $interval 天',
    };
    return [
      details,
      if (rule.until case final last?) '到 ${_date(last)}（含）',
      if (rule.count case final count?) '共 $count 次',
    ].join('，');
  }

  static String? _formatTime(
    PlanIntakeDraft draft,
    PlanIntakeField dayField,
    PlanIntakeField timeField,
  ) {
    final day = draft.value<DateTime>(dayField);
    if (day == null) return null;
    String pad(int value) => value.toString().padLeft(2, '0');
    final date = '${day.year}-${pad(day.month)}-${pad(day.day)}';
    final minutes = draft.value<int>(timeField);
    return minutes == null
        ? date
        : '$date ${pad(minutes ~/ 60)}:${pad(minutes % 60)}';
  }
}
