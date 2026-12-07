import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/plans/r2/intake/natural_plan_parser.dart';
import 'package:focus_flow/features/plans/r2/intake/plan_intake_panel.dart';

import 'package:focus_flow/shared/models/plan_reminder.dart';

typedef F = PlanIntakeField;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final now = DateTime(2026, 12, 3, 16, 30);
  const rawKey = ValueKey('intake-raw');
  const commitKey = ValueKey('intake-commit');
  const inboxKey = ValueKey('intake-inbox');

  Future<void> mount(WidgetTester tester, PlanIntakePanel panel) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: panel)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('modal has a clear cancel but cannot dismiss during commit', (
    tester,
  ) async {
    var canceled = 0;
    final pending = Completer<bool>();
    const raw = '明天上午9点整理文档';
    await mount(
      tester,
      PlanIntakePanel(
        now: now,
        initialText: raw,
        initiallySmart: true,
        modalTitle: '转为计划',
        onCancel: () => canceled++,
        onCommit: (_) => pending.future,
      ),
    );
    final cancel = find.byKey(const ValueKey('intake-cancel'));
    expect(find.text('转为计划'), findsOneWidget);
    expect(
      tester.widget<PopScope<void>>(find.byType(PopScope<void>)).canPop,
      isTrue,
    );
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    expect(canceled, 1);
    final submit = find.byKey(commitKey);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pump();
    expect(tester.widget<TextButton>(cancel).onPressed, isNull);
    expect(
      tester.widget<PopScope<void>>(find.byType(PopScope<void>)).canPop,
      isFalse,
    );
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(rawKey)).controller?.text, raw);
    expect(tester.widget<TextButton>(cancel).onPressed, isNotNull);
  });

  testWidgets(
    'deadline-only input previews its deadline without enabling Create',
    (tester) async {
      var calls = 0;
      await mount(
        tester,
        PlanIntakePanel(
          initiallySmart: true,
          now: DateTime(2026, 12, 4, 9),
          desktopHome: true,
          onCommit: (_) async {
            calls++;
            return true;
          },
        ),
      );
      await tester.enterText(
        find.byKey(rawKey),
        '今天要把计算机控制系统过一遍，截止时间是今天晚上18:00',
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('intake-preview-title')),
        findsOneWidget,
      );
      expect(find.text('把计算机控制系统过一遍'), findsOneWidget);
      final deadline = find.byKey(const ValueKey('intake-field-deadlineTime'));
      expect(
        find.descendant(of: deadline, matching: find.textContaining('18:00')),
        findsOneWidget,
      );
      expect(find.text('待补充：安排时刻'), findsOneWidget);
      final submit = find.byKey(commitKey);
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      expect(calls, 0);
    },
  );

  testWidgets('extra deadline reminders survive switching input modes', (
    tester,
  ) async {
    PlanIntakeDraft? saved;
    await mount(
      tester,
      PlanIntakePanel(
        initiallySmart: true,
        now: now,
        initialText: '明天上午9点写报告，截止到后天下午5点，提前15分钟提醒',
        onCommit: (draft) async {
          saved = draft;
          return true;
        },
      ),
    );
    final add = find.byKey(const ValueKey('intake-add-reminder-rule'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.text('按截止'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('提前 1 天'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(find.text('按截止 · 提前 1 天'), findsOneWidget);
    await tester.tap(find.text('手动配置'));
    await tester.pumpAndSettle();
    expect(find.text('按截止 · 提前 1 天'), findsOneWidget);
    await tester.ensureVisible(find.byKey(commitKey));
    await tester.tap(find.byKey(commitKey));
    await tester.pumpAndSettle();
    expect(saved?.additionalReminders, [const PlanReminder.deadline(1440)]);
    expect(saved?.value<int>(F.reminderMinutes), 15);
    expect(find.text('按截止 · 提前 1 天'), findsNothing);
  });

  testWidgets(
    'smart and manual share context, raw text and manual precedence',
    (tester) async {
      PlanIntakeDraft? latest;
      await mount(
        tester,
        PlanIntakePanel(
          initiallySmart: true,
          now: now,
          context: {F.scheduleDate: DateTime(2026, 12, 3), F.scheduleTime: 480},
          onDraftChanged: (value) => latest = value,
        ),
      );
      await tester.enterText(find.byKey(rawKey), '明天九点开会');
      await tester.pump();
      expect(latest!.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 4));
      expect(latest!.value<int>(F.scheduleTime), 540);

      await tester.tap(find.text('手动配置'));
      await tester.pumpAndSettle();
      expect(find.text('录入原文：明天九点开会'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('intake-field-title')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('intake-field-value')),
        '手动标题',
      );
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(latest!.title, '手动标题');

      await tester.tap(find.text('智能录入'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byKey(rawKey)).controller!.text,
        '明天九点开会',
      );
      await tester.enterText(find.byKey(rawKey), '后天十点写报告');
      await tester.pump();
      expect(latest!.title, '手动标题');
      expect(latest!.rawText, '后天十点写报告');
      expect(latest!.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 5));
    },
  );

  testWidgets(
    'IME composition neither replaces preview nor enables submission',
    (tester) async {
      PlanIntakeDraft? latest;
      var submissions = 0;
      await mount(
        tester,
        PlanIntakePanel(
          initiallySmart: true,
          now: now,
          onDraftChanged: (d) => latest = d,
          onCommit: (_) async {
            submissions++;
            return true;
          },
        ),
      );
      final raw = find.byKey(rawKey);
      await tester.enterText(raw, '明天上午九点开会');
      await tester.pump();
      expect(latest!.title, '开会');
      await tester.showKeyboard(raw);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '后天上午十点写报告',
          selection: TextSelection.collapsed(offset: 9),
          composing: TextRange(start: 6, end: 9),
        ),
      );
      await tester.pump();
      expect(latest!.rawText, '明天上午九点开会');
      expect(
        tester.widget<FilledButton>(find.byKey(commitKey)).onPressed,
        isNull,
      );
      expect(submissions, 0);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '后天上午十点写报告',
          selection: TextSelection.collapsed(offset: 9),
        ),
      );
      await tester.pump();
      expect(latest!.title, '写报告');
      expect(
        tester.widget<FilledButton>(find.byKey(commitKey)).onPressed,
        isNotNull,
      );
    },
  );

  testWidgets('dismissal restores raw words and suppresses fallback reminder', (
    tester,
  ) async {
    PlanIntakeDraft? latest;
    const rawText = '明天九点开会，提前15分钟提醒';
    await mount(
      tester,
      PlanIntakePanel(
        initiallySmart: true,
        now: now,
        initialText: rawText,
        context: const {F.reminderMinutes: 5},
        onDraftChanged: (d) => latest = d,
      ),
    );
    await tester.tap(find.byTooltip('取消识别：提前提醒（分钟）'));
    await tester.pumpAndSettle();
    expect(latest!.rawText, rawText);
    expect(latest!.unrecognizedText, contains('提前15分钟提醒'));
    expect(latest!.dismissed, contains(F.reminderMinutes));
    expect(latest!.fields[F.reminderMinutes], isNull);
  });

  testWidgets('conflict blocks commit; inbox sends original text only', (
    tester,
  ) async {
    var planCalls = 0;
    String? inboxText;
    const raw = '明天晚上8点学习，下午5点截止';
    await mount(
      tester,
      PlanIntakePanel(
        initiallySmart: true,
        now: now,
        initialText: raw,
        onCommit: (_) async {
          planCalls++;
          return true;
        },
        onInbox: (text) async {
          inboxText = text;
          return false;
        },
      ),
    );
    expect(find.text('截止不能早于安排。'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byKey(commitKey)).onPressed,
      isNull,
    );
    await tester.tap(find.byKey(inboxKey));
    await tester.pumpAndSettle();
    expect(planCalls, 0);
    expect(inboxText, raw);
    expect(tester.widget<TextField>(find.byKey(rawKey)).controller!.text, raw);
    expect(find.text('未保存，已保留草稿。'), findsOneWidget);
  });

  testWidgets(
    'busy commit is one-shot and only confirmed success clears text',
    (tester) async {
      final response = Completer<bool>();
      var calls = 0;
      await mount(
        tester,
        PlanIntakePanel(
          initiallySmart: true,
          now: now,
          initialText: '明天9点开会',
          onCommit: (_) {
            calls++;
            return response.future;
          },
        ),
      );
      await tester.tap(find.byKey(commitKey));
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byKey(commitKey)).onPressed,
        isNull,
      );
      expect(
        tester.widget<TextField>(find.byKey(rawKey)).controller!.text,
        '明天9点开会',
      );
      response.complete(true);
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(
        tester.widget<TextField>(find.byKey(rawKey)).controller!.text,
        isEmpty,
      );
    },
  );
  testWidgets('restored draft retains raw text and structured overrides', (
    tester,
  ) async {
    const raw = '明天上午九点开会，提前15分钟提醒';
    final cached = const NaturalPlanParser().parse(
      raw,
      now: now,
      manual: const {F.title: '已确认名称'},
      dismissed: const {F.reminderMinutes},
    );
    PlanIntakeDraft? submitted;
    await mount(
      tester,
      PlanIntakePanel(
        now: now,
        initiallySmart: false,
        initialDraft: cached,
        onCommit: (d) async {
          submitted = d;
          return false;
        },
      ),
    );
    expect(find.text('录入原文：$raw'), findsOneWidget);
    await tester.tap(find.byKey(commitKey));
    await tester.pumpAndSettle();
    expect(submitted!.title, '已确认名称');
    expect(submitted!.rawText, raw);
    expect(submitted!.dismissed, contains(F.reminderMinutes));
  });
  testWidgets('lawful date choices confirm a real shared recurrence draft', (
    tester,
  ) async {
    const raw = '今天每月最后一天晚上八点总结，持续到12月31日';
    PlanIntakeDraft? latest, saved;
    await mount(
      tester,
      PlanIntakePanel(
        initiallySmart: true,
        now: now,
        initialText: raw,
        onDraftChanged: (draft) => latest = draft,
        onCommit: (draft) async {
          saved = draft;
          return false;
        },
      ),
    );
    final submit = find.byKey(commitKey);
    final choices = find.byKey(const ValueKey('intake-legal-starts'));
    final dec31 = find.byKey(const ValueKey('intake-start-option-2026-12-31'));
    expect(choices, findsOneWidget);
    expect(dec31, findsOneWidget);
    expect(
      find.descendant(of: choices, matching: find.byType(ActionChip)),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.ensureVisible(dec31);
    await tester.tap(dec31);
    await tester.pumpAndSettle();
    expect(latest!.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 31));
    expect(latest!.fields[F.scheduleDate]!.source, PlanIntakeSource.manual);
    expect(latest!.fields[F.scheduleDate]!.spans.single.text, '今天');
    expect(latest!.title, '总结');
    expect(latest!.rawText, raw);
    expect(choices, findsNothing);
    expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(saved!.recurrenceRule!.until, DateTime(2026, 12, 31));
    expect(saved!.value<int>(F.scheduleTime), 1200);
    expect(saved!.value<DateTime>(F.deadlineDate), isNull);
  });

  testWidgets(
    'shared creation honors identical explicit roles across contexts',
    (tester) async {
      const raw = '明天9点写报告，下午5点截止，提前15分钟提醒';
      final saved = <PlanIntakeDraft>[];
      for (final (key, desktop, context) in <(String, bool, Map<F, Object>)>[
        ('desktop-home', true, {F.scheduleDate: DateTime(2026, 12, 3)}),
        ('toolbar', false, {F.scheduleDate: DateTime(2026, 12, 3)}),
        (
          'calendar-slot',
          false,
          {F.scheduleDate: DateTime(2026, 12, 8), F.scheduleTime: 630},
        ),
        ('inbox-origin', false, {}),
        ('quick-draft', false, {F.scheduleDate: DateTime(2026, 12, 11)}),
      ]) {
        await mount(
          tester,
          PlanIntakePanel(
            initiallySmart: true,
            key: ValueKey(key),
            now: now,
            desktopHome: desktop,
            context: context,
            initialText: raw,
            onCommit: (draft) async {
              saved.add(draft);
              return true;
            },
          ),
        );
        final button = find.byKey(commitKey);
        await tester.ensureVisible(button);
        expect(
          tester.widget<FilledButton>(button).onPressed,
          isNotNull,
          reason: key,
        );
        await tester.tap(button);
        await tester.pumpAndSettle();
      }
      expect(saved, hasLength(5));
      for (final draft in saved) {
        expect(draft.title, '写报告');
        expect(draft.value<DateTime>(F.scheduleDate), DateTime(2026, 12, 4));
        expect(draft.value<int>(F.scheduleTime), 540);
        expect(draft.value<DateTime>(F.deadlineDate), DateTime(2026, 12, 4));
        expect(draft.value<int>(F.deadlineTime), 1020);
        expect(draft.value<int>(F.reminderMinutes), 15);
        expect(
          draft.fields[F.deadlineDate]!.source,
          PlanIntakeSource.inherited,
        );
      }
    },
  );

  testWidgets('only visible slot defaults can supply absent schedule time', (
    tester,
  ) async {
    const text = '今天复习，截止时间是今天晚上18:00';
    for (final hasSlot in [false, true]) {
      final committed = <PlanIntakeDraft>[];
      await mount(
        tester,
        PlanIntakePanel(
          initiallySmart: true,
          key: ValueKey(hasSlot),
          now: now,
          initialText: text,
          context: {
            F.scheduleDate: DateTime(2026, 12, 5),
            if (hasSlot) F.scheduleTime: 510,
          },
          onCommit: (draft) async {
            committed.add(draft);
            return true;
          },
        ),
      );
      final submit = find.byKey(commitKey);
      await tester.ensureVisible(submit);
      expect(
        tester.widget<FilledButton>(submit).onPressed,
        hasSlot ? isNotNull : isNull,
      );
      await tester.tap(submit);
      await tester.pumpAndSettle();
      if (!hasSlot) {
        expect(committed, isEmpty);
      } else {
        expect(
          committed.single.value<DateTime>(F.scheduleDate),
          DateTime(2026, 12, 3),
        );
        expect(committed.single.value<int>(F.scheduleTime), 510);
        expect(
          committed.single.fields[F.scheduleTime]!.source,
          PlanIntakeSource.context,
        );
        expect(committed.single.value<int>(F.deadlineTime), 1080);
      }
    }
  });
}
