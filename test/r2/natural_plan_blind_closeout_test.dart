import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/plans/r2/intake/natural_plan_parser.dart';
import 'package:focus_flow/shared/models/plan_reminder.dart';

typedef F = PlanIntakeField;

void main() {
  const parser = NaturalPlanParser();
  final now = DateTime(2026, 12, 4, 9);
  PlanIntakeDraft parse(String text) => parser.parse(text, now: now);

  test('B01: a bare verb restating a scheduled task is not title text', () {
    final draft = parse('明天下午四点整理面试资料，最迟后天中午十二点交');
    expect(draft.title, '整理面试资料');
    expect(draft.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 5));
    expect(draft.value<int>(F.scheduleTime), 16 * 60);
    expect(draft.value<DateTime>(F.deadlineDate), DateTime(2026, 12, 6));
    expect(draft.value<int>(F.deadlineTime), 12 * 60);
    expect(draft.canSubmit, isTrue);
    final independent = parse('最迟明天下午六点提交实验报告');
    expect(independent.title, '提交实验报告');
    expect(independent.canSubmit, isFalse);
  });

  test('B02: postfix deadline with a modal never supplies schedule fields', () {
    final draft = parse('后天下午六点前必须提交实验报告');
    expect(draft.title, '提交实验报告');
    expect(draft.value<DateTime>(F.scheduleDate), isNull);
    expect(draft.value<int>(F.scheduleTime), isNull);
    expect(draft.value<DateTime>(F.deadlineDate), DateTime(2026, 12, 6));
    expect(draft.value<int>(F.deadlineTime), 18 * 60);
    expect(draft.canSubmit, isFalse);
    final withCalendarContext = parser.parse(
      '后天下午六点前必须提交实验报告',
      now: now,
      context: {F.scheduleDate: DateTime(2026, 12, 4)},
    );
    expect(withCalendarContext.value<int>(F.scheduleTime), isNull);
    expect(withCalendarContext.canSubmit, isFalse);
    // “需要准备” without a deadline marker is task text, not syntax.
    expect(parse('明天下午六点需要准备实验报告').title, '需要准备实验报告');
  });

  test('B03: coordinated reminder amounts inherit the last explicit basis', () {
    final draft = parse('下周二上午十点去实验室，提前一小时和十五分钟提醒');
    expect(draft.title, '去实验室');
    expect(draft.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 8));
    expect(draft.value<int>(F.scheduleTime), 10 * 60);
    expect(draft.value<int>(F.reminderMinutes), 60);
    expect(draft.additionalReminders, [PlanReminder.scheduled(15)]);
    expect(draft.canSubmit, isTrue);
    final mixed = parse('明天上午十点开会，下午八点截止，提前半小时和截止前一小时及十分钟提醒');
    expect(mixed.additionalReminders, [
      PlanReminder.deadline(60),
      PlanReminder.deadline(10),
    ]);
    expect(mixed.canSubmit, isTrue);
  });

  test(
    'B05: punctuation after explicit recurrence start does not alter title',
    () {
      final draft = parse('从下周一开始，每周一三五早上七点背单词，共十五次');
      expect(draft.title, '背单词');
      expect(draft.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 7));
      expect(draft.value<int>(F.scheduleTime), 7 * 60);
      expect(draft.value<int>(F.repeatCount), 15);
      expect(draft.value<PlanIntakeRepeat>(F.repeat)?.weekdays, [1, 3, 5]);
      expect(draft.canSubmit, isTrue);
      expect(parse('明天下午六点开始整理报告').title, '开始整理报告');
    },
  );

  test('B07: unsupported completion wording cannot create a one-off', () {
    final draft = parse('每次完成后过五天再复习一次，第一次安排在明天晚上九点');
    expect(draft.canSubmit, isFalse);
    expect(
      draft.issues.map((issue) => issue.code),
      contains('incomplete_repeat'),
    );
  });

  test(
    'B09: explicit-year New Year’s Day does not need online calendar data',
    () {
      final draft = parse('明年元旦上午十点制定学习计划');
      expect(draft.title, '制定学习计划');
      expect(draft.value<DateTime>(F.scheduleDate), DateTime(2027, 1, 1));
      expect(draft.value<int>(F.scheduleTime), 10 * 60);
      expect(draft.canSubmit, isTrue);
      final contextual = parser.parse(
        '明年元旦上午十点制定学习计划',
        now: now,
        context: {F.scheduleDate: DateTime(2026, 12, 4)},
      );
      expect(contextual.value<DateTime>(F.scheduleDate), DateTime(2027, 1, 1));
      expect(contextual.title, '制定学习计划');
      expect(contextual.canSubmit, isTrue);
      final literal = parse('找时间研读《明年元旦上午十点》');
      expect(literal.title, '找时间研读《明年元旦上午十点》');
      expect(literal.canSubmit, isFalse);
    },
  );
}
