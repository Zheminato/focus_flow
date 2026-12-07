import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_editor_sheet.dart';
import 'package:focus_flow/features/plans/r2/intake/plan_reminder_dialog.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/plan_reminder.dart';

void main() {
  testWidgets(
    'dialog warns when a relative reminder would already have fired',
    (tester) async {
      final now = DateTime(2026, 12, 4, 9);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlanReminderDialog(
              now: now,
              scheduledAt: now.add(const Duration(minutes: 5)),
              hasDeadline: false,
              initial: const PlanReminder.scheduled(15),
            ),
          ),
        ),
      );
      expect(find.textContaining('本次提醒时间已过'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '确认'))
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.text('准时'));
      await tester.pumpAndSettle();
      expect(find.textContaining('本次提醒时间已过'), findsNothing);
    },
  );
  final day = DateTime(2026, 12, 20, 9);
  final plan = PlanEntry(
    id: 'fixture-reminder',
    title: 'Fixture',
    at: day,
    createdAt: day,
    note: 'literal note ',
    reminderMinutes: 15,
  );

  testWidgets(
    'actual saved-plan editor can edit then remove a retained reminder',
    (tester) async {
      final copy = CopyController();
      addTearDown(copy.dispose);
      final results = <PlanEditorResult>[];
      await tester.pumpWidget(
        CopyScope(
          controller: copy,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => PlanEditorSheet(
                      initialDay: day,
                      initialPlan: plan,
                      manageReminders: true,
                      onSubmit: (_) => fail('Expected checked save'),
                      tryUpdate: (result) async {
                        results.add(result);
                        return results.length > 1;
                      },
                    ),
                  ),
                  child: const Text('Edit fixture'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Edit fixture'));
      await tester.pumpAndSettle();
      final rule = find.byKey(const ValueKey('plan-reminder-rule-0'));
      await tester.ensureVisible(rule);
      expect(find.text('按安排 · 提前 15 分钟'), findsOneWidget);
      await tester.tap(find.text('按安排 · 提前 15 分钟'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(ChoiceChip, '按截止').evaluate().single.widget,
        isA<ChoiceChip>().having(
          (chip) => chip.onSelected,
          'onSelected',
          isNull,
        ),
      );
      await tester.tap(find.text('提前 30 分钟'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(find.text('按安排 · 提前 30 分钟'), findsOneWidget);
      final save = find
          .descendant(
            of: find.byType(PlanEditorSheet),
            matching: find.byType(FilledButton),
          )
          .last;
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.byType(PlanEditorSheet), findsOneWidget);
      expect(results.single.reminderRules, [const PlanReminder.scheduled(30)]);
      expect(results.single.note, 'literal note ');
      await tester.ensureVisible(rule);
      tester.widget<InputChip>(rule).onDeleted!();
      await tester.pumpAndSettle();
      expect(rule, findsNothing);
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(results.last.reminderRules, isEmpty);
      expect(find.byType(PlanEditorSheet), findsNothing);
    },
  );

  test(
    'editing a reminder commits, but a rejected SQLite write never publishes',
    () async {
      final temp = await Directory.systemTemp.createTemp('saved-r2-reminder-');
      final db = await FocusFlowDatabase.open(path: '${temp.path}/fixture.db');
      addTearDown(() async {
        await db.close();
        await temp.delete(recursive: true);
      });
      final repo = await SqlitePlanRepository.load(db);
      await repo.insertCommitted(plan);
      final state = AppState.withRepositories(
        taskRepository: InMemoryTaskRepository(),
        noteRepository: InMemoryNoteRepository(),
        planRepository: repo,
        now: day,
      );
      addTearDown(state.dispose);
      Future<bool> save(PlanEntry expected, List<PlanReminder> rules) =>
          state.savePlanEditCommitted(
            expectedPlan: expected,
            editSeries: false,
            title: expected.title,
            at: expected.at,
            note: expected.note,
            schedule: expected.schedule,
            deadline: null,
            deadlineHasTime: false,
            reminderRules: rules,
          );
      expect(await save(plan, [const PlanReminder.deadline(5)]), isFalse);
      expect(await save(plan, [const PlanReminder.scheduled(30)]), isTrue);
      final committed = repo.findById(plan.id)!;
      expect(committed.effectiveReminderRules, [
        const PlanReminder.scheduled(30),
      ]);
      expect(committed.reminderMinutes, isNull);
      await db.db.execute(
        "CREATE TRIGGER reject_edit BEFORE UPDATE ON plans "
        "BEGIN SELECT RAISE(ABORT, 'fixture write failure'); END",
      );
      expect(await save(committed, []), isFalse);
      expect(repo.findById(plan.id), committed);
      final reopened = await SqlitePlanRepository.load(db);
      expect(reopened.findById(plan.id)!.effectiveReminderRules, [
        const PlanReminder.scheduled(30),
      ]);
      await db.db.execute('DROP TRIGGER reject_edit');
      expect(await save(committed, []), isTrue);
      final cleared = (await SqlitePlanRepository.load(db)).findById(plan.id)!;
      expect(cleared.effectiveReminderRules, isEmpty);
      expect(cleared.note, 'literal note ');
    },
    skip: !Platform.isWindows,
  );
}
