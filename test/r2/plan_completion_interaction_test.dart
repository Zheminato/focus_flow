import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_scope.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/plans/presentation/widgets/planner_interactions.dart';
import 'package:focus_flow/features/plans/r2/recurrence/recurrence_engine.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'live planner interaction asks before restoring over edited history',
    (tester) async {
      late Directory folder;
      late FocusFlowDatabase db;
      late AppState state;
      const seriesId = 'widget-series';
      final today = DateUtils.dateOnly(DateTime.now());
      final firstId = PlanEntry.chainOccurrenceId(seriesId, 1);
      final nextId = PlanEntry.chainOccurrenceId(seriesId, 2);
      await tester.runAsync(() async {
        folder = await Directory.systemTemp.createTemp('ff-chain-ui-');
        db = await FocusFlowDatabase.open(path: '${folder.path}/test.db');
        final repo = await SqlitePlanRepository.load(db);
        state = AppState.withRepositories(
          taskRepository: InMemoryTaskRepository(),
          noteRepository: InMemoryNoteRepository(),
          planRepository: repo,
          now: today,
        );
        await state.createPlanCommitted(
          id: seriesId,
          title: 'UI recurrence',
          at: today,
          schedule: PlanSchedule.daily,
          recurrence: RecurrenceRule(
            frequency: RecurrenceFrequency.afterCompletion,
            interval: 1,
          ),
        );
      });
      addTearDown(() async {
        state.dispose();
        await db.close();
        await folder.delete(recursive: true);
      });
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => Column(
                  children: [
                    TextButton(
                      onPressed: () => PlannerInteractions(context).setStatus(
                        state.planById(firstId)!,
                        PlanStatus.completed,
                      ),
                      child: const Text('Complete fixture'),
                    ),
                    TextButton(
                      onPressed: () => PlannerInteractions(
                        context,
                      ).setStatus(state.planById(firstId)!, PlanStatus.pending),
                      child: const Text('Undo fixture'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.runAsync(() async {
          await tester.tap(finder);
          await Future<void>.delayed(const Duration(milliseconds: 160));
        });
        await tester.pumpAndSettle();
      }

      Future<void> until(bool Function() condition) async {
        for (var attempt = 0; attempt < 45 && !condition(); attempt++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 65)),
          );
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(
          condition(),
          isTrue,
          reason: 'Expected asynchronous SQLite action to complete.',
        );
      }

      await tap(find.text('Complete fixture'));
      await until(() => state.planById(nextId) != null);
      expect(state.planById(nextId), isNotNull);
      expect(state.updatePlan(nextId, title: 'Edited successor'), isTrue);
      await tap(find.text('Undo fixture'));
      await until(() => find.text('后继任务已有记录').evaluate().isNotEmpty);
      expect(find.text('后继任务已有记录'), findsOneWidget);
      expect(state.plansOn(today).length, 1);
      await tap(find.text('另存待办'));
      for (
        var attempt = 0;
        attempt < 15 && state.plansOn(today).length < 2;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 70)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(find.text('后继任务已有记录'), findsNothing);
      expect(find.text('写入失败，原有任务未修改。'), findsNothing);
      expect(state.plansOn(today).length, 2);
      expect(state.planById(firstId)?.isDone, isTrue);
      expect(state.planById(nextId)?.title, 'Edited successor');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !Platform.isWindows,
  );
}
