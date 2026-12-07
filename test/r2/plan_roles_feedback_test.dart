import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/plans/r2/intake/natural_plan_parser.dart';

typedef F = PlanIntakeField;

void main() {
  final now = DateTime(2026, 12, 4, 9);
  const parser = NaturalPlanParser();
  const feedback = '今天要把计算机控制系统过一遍，截止时间是今天晚上18:00';
  PlanIntakeDraft parse(String raw, {Map<F, Object> manual = const {}}) =>
      parser.parse(raw, now: now, manual: manual);

  test(
    'user example: explicit deadline must not supply a missing start time',
    () {
      final date = DateTime(2026, 12, 4);
      final draft = parse(feedback);
      expect(draft.rawText, feedback);
      expect(draft.title, '把计算机控制系统过一遍');
      expect(draft.value<DateTime>(F.scheduleDate), date);
      expect(draft.value<int>(F.scheduleTime), isNull);
      expect(draft.value<DateTime>(F.deadlineDate), date);
      expect(draft.value<int>(F.deadlineTime), 1080);
      expect(draft.missing, {F.scheduleTime});
      expect(draft.canSubmit, isFalse);
      expect(
        parse(feedback, manual: {F.scheduleTime: 17 * 60}).canSubmit,
        isTrue,
      );
      expect(
        parse(feedback, manual: {F.scheduleTime: 19 * 60}).canSubmit,
        isFalse,
      );
    },
  );

  test('named deadline fields preserve genuine schedule time and text', () {
    for (final marker in ['截止时间是', '截止时间：', '截止时刻为', '截止到', '最迟']) {
      final draft = parse('今天上午9点复查截止阀，${marker}明天下午6点');
      expect(draft.title, '复查截止阀', reason: marker);
      expect(draft.value<int>(F.scheduleTime), 9 * 60, reason: marker);
      expect(
        draft.value<DateTime>(F.deadlineDate),
        DateTime(2026, 12, 5),
        reason: marker,
      );
      expect(draft.value<int>(F.deadlineTime), 18 * 60, reason: marker);
      expect(draft.canSubmit, isTrue, reason: marker);
    }
  });

  test('invalid or incomplete deadline remains a confirmation issue, not an arrangement', () {
    final bad = parse('今天把报告过一遍，截止时间是今天晚上27:00');
    expect(bad.value<int>(F.scheduleTime), isNull);
    expect(bad.issues.any((issue) => issue.field == F.deadlineTime), isTrue);
    expect(bad.canSubmit, isFalse);
    final incomplete = parse('今天上午9点写报告，截止时间是');
    expect(
      incomplete.issues.any((issue) => issue.code == 'incomplete_deadline'),
      isTrue,
    );
    expect(incomplete.canSubmit, isFalse);
  });
}
