import 'package:focus_flow/features/plans/r2/intake/natural_plan_parser.dart';
import 'package:focus_flow/shared/models/plan_reminder.dart';
import 'package:flutter_test/flutter_test.dart';

typedef F = PlanIntakeField;
typedef K = PlanIntakeRepeatKind;

void main() {
  const parser = NaturalPlanParser();
  final now = DateTime(2026, 12, 4, 18, 33);
  PlanIntakeDraft parse(String input) => parser.parse(
    input,
    now: now,
    context: {F.scheduleDate: DateTime(2026, 12, 4)},
  );

  test('P0: postfix due dates never become the schedule', () {
    final draft = parse('论文初稿必须在下周三晚上8点之前交');
    expect(draft.value<int>(F.scheduleTime), isNull);
    expect(draft.value<DateTime>(F.deadlineDate), DateTime(2026, 12, 9));
    expect(draft.value<int>(F.deadlineTime), 20 * 60);
    expect(draft.canSubmit, isFalse);
    expect(draft.title, isNot(contains('必须在')));
    expect(draft.title, isNot(contains('之前')));
    final independent = parse('今天下午两点写实验报告，晚上六点前完成');
    expect(independent.title, '写实验报告');
    expect(independent.value<int>(F.scheduleTime), 14 * 60);
    expect(independent.value<int>(F.deadlineTime), 18 * 60);
    expect(independent.canSubmit, isTrue);
    final crossDay = parse('明天上午9点开始复习，后天晚上10点之前完成');
    expect(crossDay.value<int>(F.scheduleTime), 540);
    expect(crossDay.value<DateTime>(F.deadlineDate), DateTime(2026, 12, 6));
    expect(crossDay.value<int>(F.deadlineTime), 1320);
  });

  test(
    'P0: repeat semantics survive or are blocked, never degrade to one-off',
    () {
      for (final (raw, kind) in [
        ('每个月15号晚上八点检查本月支出', K.monthly),
        ('每个月最后一天晚上九点做月度总结', K.monthlyLastDay),
        ('今天下午四点复习单词，完成后每隔两天再复习', K.afterCompletion),
        ('明天晚上八点打扫寝室，每次完成后隔三天再安排一次', K.afterCompletion),
      ]) {
        final draft = parse(raw);
        expect(
          draft.value<PlanIntakeRepeat>(F.repeat)?.kind,
          kind,
          reason: raw,
        );
      }
      final incompatible = parse('每年12月1日上午九点整理年度资料');
      expect(
        incompatible.value<DateTime>(F.scheduleDate),
        DateTime(2027, 12, 1),
      );
      expect(incompatible.canSubmit, isFalse);
      final count = parse('从明天开始每天晚上七点复习，连续十次');
      expect(count.title, '复习');
      expect(count.value<int>(F.repeatCount), 10);
      expect(count.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 5));
      final until = parse('从明天开始每天晚上八点刷面试题，一直到12月20日');
      expect(until.value<DateTime>(F.repeatUntil), DateTime(2026, 12, 20));
      expect(until.value<DateTime>(F.deadlineDate), isNull);
      expect(until.title, '刷面试题');
      final nth = parse('每个月第二个星期一上午十点开组会');
      expect(nth.canSubmit, isFalse, reason: 'candidate date is unconfirmed');
      expect(nth.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 14));
      expect(nth.value<PlanIntakeRepeat>(F.repeat)!.nth, 2);
      expect(nth.value<PlanIntakeRepeat>(F.repeat)!.weekdays, [1]);
      final biWeekly = parse('从下周一开始每隔两周的周一下午三点开例会');
      expect(biWeekly.title, '开例会');
      expect(biWeekly.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 7));
      expect(biWeekly.value<PlanIntakeRepeat>(F.repeat)!.interval, 2);
      final twoDays = parse('从下周开始每周一和周三晚上八点学习STM32');
      expect(twoDays.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 7));
      expect(twoDays.value<PlanIntakeRepeat>(F.repeat)!.weekdays, [1, 3]);
      expect(twoDays.title, '学习STM32');
    },
  );

  test(
    'P0: ambiguous times require confirmation; explicit date and title intact',
    () {
      final next = parse('明年1月1日上午九点制定新年计划');
      expect(next.title, '制定新年计划');
      expect(next.value<DateTime>(F.scheduleDate), DateTime(2027));
      expect(next.canSubmit, isTrue);
      final movie = parse('明天下午三点观看电影《明日边缘》');
      expect(movie.title, '观看电影《明日边缘》');
      expect(movie.canSubmit, isTrue);
      final bare = parse('明天八点开会');
      expect(bare.issues.any((i) => i.code == 'ambiguous_half_day'), isTrue);
      expect(bare.canSubmit, isFalse);
      final near = parse('明儿下午三点左右去趟实验室');
      expect(near.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 5));
      expect(near.value<int>(F.scheduleTime), 900);
      expect(near.canSubmit, isFalse);
      final quarter = parse('今晚七点一刻把课设代码再过一遍');
      expect(quarter.value<int>(F.scheduleTime), 1155);
      expect(quarter.title, '把课设代码再过一遍');
      expect(quarter.canSubmit, isTrue);
    },
  );

  test(
    'full-width digits match at exact raw spans; half-hours are 30 minutes',
    () {
      const raw = '今天下午３：３０修改BMS-48Pro代码，１８：００截止';
      final full = parse(raw);
      expect(full.value<int>(F.scheduleTime), 930);
      expect(full.value<int>(F.deadlineTime), 1080);
      expect(full.title, '修改BMS-48Pro代码');
      expect(full.fields[F.scheduleTime]!.spans.single.text, '下午３：３０');
      expect(full.rawText, raw);
      final reminder = parse('明天下午三点开会，提前半小时提醒我');
      expect(reminder.value<int>(F.reminderMinutes), 30);
      expect(reminder.title, '开会');
      expect(reminder.canSubmit, isTrue);
    },
  );
  test('multiple reminders and roles are independent', () {
    final multi = parse('后天上午十点去面试，提前一天和提前一小时分别提醒我');
    expect(multi.title, '去面试');
    expect(multi.value<int>(F.reminderMinutes), 1440);
    expect(multi.additionalReminders, [const PlanReminder.scheduled(60)]);
    expect(multi.canSubmit, isTrue);

    final due = parse('明天上午九点写报告，晚上六点截止，截止前两小时提醒我');
    expect(due.title, '写报告');
    expect(due.value<int>(F.scheduleTime), 540);
    expect(due.value<int>(F.deadlineTime), 1080);
    expect(due.additionalReminders, [const PlanReminder.deadline(120)]);
    expect(due.canSubmit, isTrue);

    final dismissed = parser.parse(
      multi.rawText,
      now: now,
      dismissedReminders: {const PlanReminder.scheduled(60)},
    );
    expect(dismissed.additionalReminders, isEmpty);
    expect(dismissed.unrecognizedText, contains('提前一小时'));
    expect(dismissed.value<int>(F.reminderMinutes), 1440);
    expect(parse('明天上午九点写报告，截止前两小时提醒我').canSubmit, isFalse);
    expect(parse('今晚7:15整理课设').value<int>(F.scheduleTime), 19 * 60 + 15);
  });
}
