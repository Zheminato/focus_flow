import 'package:flutter_test/flutter_test.dart';

import 'package:focus_flow/features/plans/r2/intake/natural_plan_parser.dart';

typedef F = PlanIntakeField;
typedef K = PlanIntakeRepeatKind;
typedef S = PlanIntakeSource;

void main() {
  const parser = NaturalPlanParser();
  final now = DateTime(2026, 12, 3, 16, 40);
  PlanIntakeDraft parse(String s) => parser.parse(s, now: now);

  group('T28: local civil dates, hours and source spans', () {
    test('minimum coverage for precise schedules', () {
      final examples = [
        ('明天上午9点复习STM32', DateTime(2026, 12, 4), 540, '复习STM32'),
        ('后天下午三点去图书馆', DateTime(2026, 12, 5), 900, '去图书馆'),
        ('明天上午九点半开会', DateTime(2026, 12, 4), 570, '开会'),
        ('下星期三18:25开会', DateTime(2026, 12, 9), 1105, '开会'),
        ('2028-02-29 06:00晨跑', DateTime(2028, 2, 29), 360, '晨跑'),
        ('二〇二七年一月二日晚上九点写作', DateTime(2027, 1, 2), 1260, '写作'),
      ];
      for (final (raw, date, time, title) in examples) {
        final d = parse(raw);
        expect(d.canSubmit, isTrue, reason: raw);
        expect(d.rawText, raw);
        expect(d.title, title);
        expect(d.value<DateTime>(F.scheduleDate), date);
        expect(d.value<int>(F.scheduleTime), time);
        for (final f in [F.title, F.scheduleDate, F.scheduleTime]) {
          final c = d.fields[f]!;
          final span = c.spans.single;
          expect(raw.substring(span.start, span.end), span.text);
          expect(c.source, S.explicit);
        }
      }
    });

    test('calendar boundaries and invalid leap dates', () {
      expect(
        parser
            .parse('明天九点开会', now: DateTime(2026, 12, 31))
            .value<DateTime>(F.scheduleDate),
        DateTime(2027),
      );
      expect(
        parser
            .parse('后天九点开会', now: DateTime(2028, 2, 28))
            .value<DateTime>(F.scheduleDate),
        DateTime(2028, 3),
      );
      expect(
        parse('2027-02-29 08:10开会').issues.any((i) => i.code == 'invalid_date'),
        isTrue,
      );
      expect(parse('明天24:00写材料').canSubmit, isFalse);
    });

    test('preserves chapters, identifiers and number quantities', () {
      for (final raw in [
        '复习第三章和第五章',
        '整理 STM32F407 和 CAN2 的笔记',
        '记录列表第3点',
        '买两斤米和3本书',
      ]) {
        final d = parse(raw);
        expect(d.title, raw);
        expect(d.unrecognizedText, raw);
        expect(d.missing, {F.scheduleDate, F.scheduleTime});
      }
    });
  });

  group('T29: role separation and validation', () {
    test('timed deadline inherits date only when schedule date is known', () {
      final d = parse('明天9点写报告，下午5点截止');
      expect(d.canSubmit, isTrue);
      expect(d.title, '写报告');
      expect(d.value<int>(F.scheduleTime), 540);
      expect(d.value<int>(F.deadlineTime), 1020);
      expect(d.value<DateTime>(F.deadlineDate), DateTime(2026, 12, 4));
      expect(d.fields[F.deadlineDate]!.source, S.inherited);
    });

    test('date-only deadline and cross-day timed deadline', () {
      final d = parse('明天上午9点写报告，后天截止');
      expect(d.canSubmit, isTrue);
      expect(d.value<DateTime>(F.deadlineDate), DateTime(2026, 12, 5));
      expect(d.fields[F.deadlineTime], isNull);
      final timed = parse('明天上午9点写报告，截止到后天下午5点');
      expect(timed.canSubmit, isTrue);
      expect(timed.value<DateTime>(F.deadlineDate), DateTime(2026, 12, 5));
      expect(timed.value<int>(F.deadlineTime), 1020);
    });

    test(
      'relative reminder does not alter schedule and has a reversible span',
      () {
        final d = parse('明天上午10点开会，提前15分钟提醒');
        expect(d.canSubmit, isTrue);
        expect(d.value<int>(F.scheduleTime), 600);
        expect(d.value<int>(F.reminderMinutes), 15);
        expect(d.fields[F.reminderMinutes]!.spans.single.text, '提前15分钟提醒');
      },
    );

    test(
      'does not turn reminder, only time, or only date into a valid plan',
      () {
        final d = parse('明天提醒我交作业');
        expect(d.canSubmit, isFalse);
        expect(d.fields.containsKey(F.scheduleDate), isFalse);
        expect(d.issues.any((i) => i.field == F.reminderMinutes), isTrue);
        expect(parse('九点复习').missing, {F.scheduleDate});
        expect(parse('明天复习').missing, {F.scheduleTime});
        expect(parse('有空整理一下笔记').missing, {F.scheduleDate, F.scheduleTime});
      },
    );

    test(
      'rejects deadlines before arrangement and multiple arrangement times',
      () {
        expect(
          parse('明天晚上8点学习，下午5点截止').issues
              .any((i) => i.code == 'deadline_before_schedule'),
          isTrue,
        );
        expect(parse('明天9点或10点学习').canSubmit, isFalse);
      },
    );
  });

  group('T30: fixed and completion-relative recurrence candidates', () {
    test(
      'candidate date is visible, matching, and never silently submitted',
      () {
        final daily = parse('每天晚上8点背单词');
        expect(daily.value<PlanIntakeRepeat>(F.repeat)!.kind, K.daily);
        expect(daily.value<int>(F.scheduleTime), 1200);
        expect(daily.fields[F.scheduleDate]!.source, S.suggested);
        expect(daily.canSubmit, isFalse);
        final weekly = parse('每周一三五晚上7点跑步');
        expect(weekly.value<PlanIntakeRepeat>(F.repeat)!.weekdays, [1, 3, 5]);
        expect(weekly.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 4));
        expect(parse('工作日上午9点开会').issues.single.code, 'confirm_start');
        expect(
          parse('每月最后一天晚上8点总结').value<DateTime>(F.scheduleDate),
          DateTime(2026, 12, 31),
        );
        expect(
          parse('每年2月29日08:00清点').value<DateTime>(F.scheduleDate),
          DateTime(2028, 2, 29),
        );
      },
    );

    test('weekday range is not silently truncated', () {
      final week = parse('每周一到五晚上8点测试');
      expect(week.value<PlanIntakeRepeat>(F.repeat)!.weekdays, [1, 2, 3, 4, 5]);
      expect(week.title, '测试');
    });

    test('ordinary reminder and deadline words can be part of a title', () {
      final d = parse('明天上午9点复查截止阀和提醒事项');
      expect(d.title, '复查截止阀和提醒事项');
      expect(d.canSubmit, isTrue);
    });

    test('completion-relative and fixed intervals require missing fields', () {
      final fixed = parse('每隔三天复习CAN通信');
      expect(fixed.value<PlanIntakeRepeat>(F.repeat)!.interval, 3);
      expect(fixed.value<PlanIntakeRepeat>(F.repeat)!.kind, K.intervalDays);
      expect(fixed.missing, {F.scheduleDate, F.scheduleTime});
      final completed = parse('每次完成后三天复习英语');
      expect(
        completed.value<PlanIntakeRepeat>(F.repeat)!.kind,
        K.afterCompletion,
      );
      expect(completed.value<PlanIntakeRepeat>(F.repeat)!.interval, 3);
      expect(completed.missing, {F.scheduleDate, F.scheduleTime});
      expect(parse('每隔零天复习').issues.single.code, 'invalid_repeat');
    });

    test('separate count/inclusive end, and reject incompatible start', () {
      final d = parse('每天晚上9点学习，持续到月底');
      expect(d.value<DateTime>(F.repeatUntil), DateTime(2026, 12, 31));
      expect(d.value<DateTime>(F.deadlineDate), isNull);
      expect(parse('每天明天晚上9点学习，共五次').value<int>(F.repeatCount), 5);
      expect(parse('每周一今天9点开会').canSubmit, isFalse);
      expect(
        parse('每天后天9点开会，持续到今天').issues.any((i) => i.code == 'end_before_start'),
        isTrue,
      );
    });
  });

  group(
    'T31/T32/T34: context, manual overrides and nondestructive preview',
    () {
      test('explicit beats context, manual beats later explicit parse', () {
        final d = parser.parse(
          '后天下午3点开会',
          now: now,
          context: {
            F.scheduleDate: DateTime(2026, 12, 12),
            F.scheduleTime: 750,
          },
          manual: {F.scheduleTime: 420},
        );
        expect(d.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 5));
        expect(d.value<int>(F.scheduleTime), 420);
        expect(d.fields[F.scheduleTime]!.source, S.manual);
        expect(d.canSubmit, isTrue);
        final blank = parser.parse(
          '开会',
          now: now,
          context: {
            F.scheduleDate: DateTime(2026, 12, 12),
            F.scheduleTime: 750,
          },
        );
        expect(blank.fields[F.scheduleTime]!.source, S.context);
      });

      test(
        'reparse after label dismissal restores text and suppresses default',
        () {
          const raw = '明天9点开会，提前15分钟提醒';
          final d = parser.parse(
            raw,
            now: now,
            context: {F.scheduleTime: 500, F.reminderMinutes: 10},
            dismissed: {F.scheduleTime, F.reminderMinutes},
          );
          expect(d.rawText, raw);
          expect(d.unrecognizedText, contains('9点'));
          expect(d.unrecognizedText, contains('提前15分钟提醒'));
          expect(d.fields[F.reminderMinutes], isNull);
          expect(d.fields[F.scheduleTime], isNull);
        },
      );

      test(
        'manual confirmation clears related parser warning but not conflict',
        () {
          final confirmed = parser.parse(
            '每天晚上8点背单词',
            now: now,
            manual: {F.scheduleDate: DateTime(2026, 12, 3)},
          );
          expect(confirmed.canSubmit, isTrue);
          final conflict = parser.parse(
            '明天晚上8点学习，下午5点截止',
            now: now,
            manual: {F.scheduleTime: 1100},
          );
          expect(conflict.canSubmit, isFalse);
          expect(parse('明天晚上8点学习').fields[F.reminderMinutes], isNull);
        },
      );

      test(
        'pure repeated preview is deterministic and retains unsupported raw',
        () {
          const input = '以后有机会整理一下';
          final results = List.generate(2, (_) => parse(input));
          for (final result in results) {
            expect(result.rawText, input);
            expect(result.unrecognizedText, input);
            expect(result.canSubmit, isFalse);
          }
        },
      );
    },
  );
}
