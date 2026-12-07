import 'package:focus_flow/features/plans/r2/intake/natural_plan_parser.dart';
import 'package:focus_flow/features/plans/r2/recurrence/recurrence_engine.dart';
import 'package:flutter_test/flutter_test.dart';

typedef F = PlanIntakeField;
typedef K = PlanIntakeRepeatKind;
typedef S = PlanIntakeSource;

// Normative R2 09 examples, separate from the 50 observed Polish1 audit cases.
void main() {
  const parser = NaturalPlanParser();
  final reference = DateTime(2026, 12, 3, 16, 40);
  DateTime dec(int day) => DateTime(2026, 12, day);
  PlanIntakeDraft parse(String raw) => parser.parse(raw, now: reference);

  PlanIntakeDraft precise(String raw, int day, int clock, String title) {
    final d = parse(raw);
    expect(d.rawText, raw);
    expect(d.title, title);
    expect(d.value<DateTime>(F.scheduleDate), dec(day));
    expect(d.value<int>(F.scheduleTime), clock);
    expect(d.fields[F.scheduleDate]!.source, S.explicit);
    expect(d.fields[F.scheduleTime]!.source, S.explicit);
    expect(d.canSubmit, isTrue);
    return d;
  }

  PlanIntakeDraft anchored(
    String raw,
    K kind,
    int day,
    int clock,
    String title,
  ) {
    final d = parse(raw);
    expect(d.title, title);
    expect(d.value<PlanIntakeRepeat>(F.repeat)?.kind, kind);
    expect(d.fields[F.scheduleDate]!.source, S.suggested);
    expect(d.value<DateTime>(F.scheduleDate), dec(day));
    expect(d.value<int>(F.scheduleTime), clock);
    expect(d.legalStartDates, isNotEmpty);
    expect(d.legalStartDates.first, dec(day));
    expect(d.issues.map((i) => i.code), contains('confirm_start'));
    expect(d.canSubmit, isFalse);
    final confirmed = parser.parse(
      raw,
      now: reference,
      manual: {F.scheduleDate: d.legalStartDates.first},
    );
    expect(confirmed.canSubmit, isTrue);
    expect(confirmed.fields[F.scheduleDate]!.source, S.manual);
    expect(confirmed.value<int>(F.scheduleTime), clock);
    expect(confirmed.rawText, d.rawText);
    expect(confirmed.title, d.title);
    return confirmed;
  }

  test('09-01 tomorrow explicit AM and STM32', () {
    precise('明天上午9点复习STM32', 4, 9 * 60, '复习STM32');
  });
  test('09-02 day after tomorrow and spoken PM', () {
    precise('后天下午三点去图书馆', 5, 15 * 60, '去图书馆');
  });
  test('09-03 colloquial half hour', () {
    precise('明天上午九点半开会', 4, 9 * 60 + 30, '开会');
  });
  test('09-04 daily clock has a visible, confirmable starting day', () {
    anchored('每天晚上8点背单词', K.daily, 3, 20 * 60, '背单词');
  });
  test('09-05 weekly list suggests Friday, not Thursday', () {
    final d = anchored('每周一三五晚上7点跑步', K.weekly, 4, 19 * 60, '跑步');
    expect(d.value<PlanIntakeRepeat>(F.repeat)!.weekdays, [1, 3, 5]);
    expect(d.recurrenceRule!.weekdays, {1, 3, 5});
  });
  test('09-06 formal Arabic 9 o’clock is valid; PM deadline inherits day', () {
    // Do not extrapolate the extended “八点” ambiguity test to this normative
    // exact case, which explicitly expects fast creation without confirmation.
    final d = precise('明天9点写报告，下午5点截止', 4, 9 * 60, '写报告');
    expect(d.value<DateTime>(F.deadlineDate), dec(4));
    expect(d.value<int>(F.deadlineTime), 17 * 60);
    expect(d.fields[F.deadlineDate]!.source, S.inherited);
    expect(d.fields[F.deadlineTime]!.source, S.explicit);
  });
  test('09-07 explicitly cross-day, date-only deadline', () {
    final d = precise('明天上午9点写报告，后天截止', 4, 9 * 60, '写报告');
    expect(d.value<DateTime>(F.deadlineDate), dec(5));
    expect(d.fields[F.deadlineDate]!.source, S.explicit);
    expect(d.value<int>(F.deadlineTime), isNull);
  });
  test('09-08 fixed interval never invents first schedule time', () {
    final d = parse('每隔三天复习CAN通信');
    expect(d.title, '复习CAN通信');
    expect(d.value<PlanIntakeRepeat>(F.repeat)!.kind, K.intervalDays);
    expect(d.recurrenceRule!.frequency, RecurrenceFrequency.daily);
    expect(d.recurrenceRule!.interval, 3);
    expect(d.missing, {F.scheduleDate, F.scheduleTime});
    expect(d.canSubmit, isFalse);
  });
  test('09-09 after completion is not a fixed interval', () {
    final d = parse('每次完成后三天复习英语');
    expect(d.title, '复习英语');
    expect(d.recurrenceRule!.frequency, RecurrenceFrequency.afterCompletion);
    expect(d.recurrenceRule!.interval, 3);
    expect(d.missing, {F.scheduleDate, F.scheduleTime});
    expect(d.canSubmit, isFalse);
  });
  test('09-10 every month’s last day at 20:00', () {
    final d = anchored('每月最后一天晚上8点总结', K.monthlyLastDay, 31, 20 * 60, '总结');
    expect(d.recurrenceRule!.frequency, RecurrenceFrequency.monthly);
    expect(d.recurrenceRule!.monthlyPattern, MonthlyPattern.lastDay);
  });
  test('09-11 15 minutes before 10:00 means 09:45, not 10:15', () {
    final d = precise('明天上午10点开会，提前15分钟提醒', 4, 10 * 60, '开会');
    expect(d.value<int>(F.reminderMinutes), 15);
    expect(d.fields[F.reminderMinutes]!.spans.single.text, '提前15分钟提醒');
    expect(
      d.value<int>(F.scheduleTime)! - d.value<int>(F.reminderMinutes)!,
      585,
    );
    expect(d.value<DateTime>(F.deadlineDate), isNull);
  });
  test(
    '09-12 inclusive month-end belongs to recurrence, not hard deadline',
    () {
      final d = anchored('每天晚上9点学习，持续到月底', K.daily, 3, 21 * 60, '学习');
      expect(d.value<DateTime>(F.repeatUntil), dec(31));
      expect(d.recurrenceRule!.until, dec(31));
      expect(RecurrenceEngine.validate(d.recurrenceRule!, dec(31)), isNull);
      expect(
        RecurrenceEngine.validate(d.recurrenceRule!, DateTime(2027)),
        RecurrenceIssue.invalidEnd,
      );
      expect(d.fields[F.deadlineDate], isNull);
    },
  );
  test('09-13 same-day deadline earlier than schedule blocks creation', () {
    final d = parse('明天晚上8点学习，下午5点截止');
    expect(d.value<int>(F.scheduleTime), 20 * 60);
    expect(d.value<DateTime>(F.deadlineDate), dec(4));
    expect(d.value<int>(F.deadlineTime), 17 * 60);
    expect(
      d.issues.map((issue) => issue.code),
      contains('deadline_before_schedule'),
    );
    expect(d.canSubmit, isFalse);
  });
  test('09-14 chapters are not dates, clocks or counts', () {
    const title = '复习第三章和第五章';
    final d = parse(title);
    expect(d.title, title);
    expect(d.rawText, title);
    expect(d.fields.keys, [F.title]);
    expect(d.missing, {F.scheduleDate, F.scheduleTime});
    expect(d.canSubmit, isFalse);
  });
  test('09-15 technical identifiers stay in original title', () {
    const title = '整理 STM32F407 和 CAN2 的笔记';
    final d = parse(title);
    expect(d.title, title);
    expect(d.rawText, title);
    expect(d.fields.keys, [F.title]);
    expect(d.missing, {F.scheduleDate, F.scheduleTime});
    expect(d.canSubmit, isFalse);
  });
  test('09-16 reminder-only date never becomes arrangement date', () {
    final d = parse('明天提醒我交作业');
    expect(d.fields[F.scheduleDate], isNull);
    expect(d.fields[F.scheduleTime], isNull);
    expect(d.fields[F.reminderMinutes], isNull);
    expect(d.additionalReminders, isEmpty);
    expect(
      d.issues.any(
        (issue) => issue.field == F.reminderMinutes && issue.blocking,
      ),
      isTrue,
    );
    expect(d.canSubmit, isFalse);
  });
  test('09-17 no invented date for unstructured collection', () {
    const raw = '有空整理一下笔记';
    final d = parse(raw);
    expect(d.rawText, raw);
    expect(d.title, raw);
    expect(d.missing, {F.scheduleDate, F.scheduleTime});
    expect(d.canSubmit, isFalse);
  });
}
