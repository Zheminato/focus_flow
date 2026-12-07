import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/plans/r2/intake/commit_plan_draft.dart';
import 'package:focus_flow/features/plans/r2/intake/natural_plan_parser.dart';
import 'package:focus_flow/features/plans/r2/intake/plan_intake_panel.dart';
import 'package:focus_flow/features/reminders/r2/reminder_defaults.dart';
import 'package:focus_flow/shared/models/plan_reminder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 4, 8);
  const parser = NaturalPlanParser();

  testWidgets('shared intake displays and can remove the opt-in default', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({R2ReminderDefaults.key: 15});
    PlanIntakeDraft? submitted;
    Future<void> launch() => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlanIntakePanel(
            now: now,
            initialText: '今天上午9点复习笔记',
            onCommit: (draft) async {
              submitted = draft;
              return true;
            },
          ),
        ),
      ),
    );
    await launch();
    await tester.pumpAndSettle();
    final chip = find.byKey(const ValueKey('intake-default-reminder'));
    expect(chip, findsOneWidget);
    expect(find.text('默认 · 按安排 · 提前 15 分钟'), findsOneWidget);
    await tester.tap(find.byTooltip('仅取消本次默认提醒'));
    await tester.pumpAndSettle();
    expect(chip, findsNothing);
    await tester.tap(find.byKey(const ValueKey('intake-commit')));
    await tester.pumpAndSettle();
    expect(submitted!.defaultReminderResolved, isTrue);
    expect(submitted!.defaultReminderMinutes, isNull);
    expect(await R2ReminderDefaults.read(), 15);
  });

  test('default, explicit, per-draft removal and blocking ambiguous reminder are evaluated in commit', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await R2ReminderDefaults.read(), isNull);
    expect(await R2ReminderDefaults.write(15), isTrue);
    final fixture = await Directory.systemTemp.createTemp(
      'r2-default-reminder-',
    );
    final db = await FocusFlowDatabase.open(path: '${fixture.path}/fixture.db');
    final repository = await SqlitePlanRepository.load(db);
    final state = AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      planRepository: repository,
      now: now,
    );
    addTearDown(() async {
      state.dispose();
      await db.close();
      await fixture.delete(recursive: true);
    });

    final ordinary = parser.parse('明天上午9点复习笔记', now: now);
    final withDefault = await commitR2PlanDraft(state, ordinary);
    expect(withDefault!.effectiveReminderRules, [
      const PlanReminder.scheduled(15),
    ]);
    final explicit = await commitR2PlanDraft(
      state,
      parser.parse('明天上午10点复习第二章，提前5分钟提醒', now: now),
    );
    expect(explicit!.effectiveReminderRules, [const PlanReminder.scheduled(5)]);
    final optedOut = await commitR2PlanDraft(
      state,
      parser.parse('明天上午11点复习第三章', now: now).withDefaultReminder(null),
    );
    expect(optedOut!.effectiveReminderRules, isEmpty);

    final ambiguous = parser.parse('明天上午11点复习，提前一会儿提醒', now: now);
    expect(ambiguous.allowsDefaultReminder, isFalse);
    expect(await commitR2PlanDraft(state, ambiguous), isNull);
    expect(await db.countRows('plans'), 3);

    expect(await R2ReminderDefaults.write(null), isTrue);
    expect(await R2ReminderDefaults.read(), isNull);
  }, skip: !Platform.isWindows);
}
