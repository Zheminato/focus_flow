import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/app/state/app_scope.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/home/presentation/home_page.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final day = DateTime(2026, 12, 4);
final now = DateTime(2026, 12, 4, 12);
final yesterday = DateTime(2026, 12, 3, 9);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('older batch saves only the confirmed rows atomically and preserves fixed next occurrence', () async {
    final dir = await Directory.systemTemp.createTemp('focusflow-batch-');
    final db = await FocusFlowDatabase.open(path: '${dir.path}/fixture.db');
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    final repo = await SqlitePlanRepository.load(db);
    final app = _app(repo);
    addTearDown(app.dispose);
    final older = (await app.createPlanCommitted(
      title: 'older',
      at: yesterday,
    ))!;
    final other = (await app.createPlanCommitted(
      title: 'other',
      at: yesterday,
    ))!;
    final today = (await app.createPlanCommitted(title: 'today', at: now))!;
    final root = (await app.createPlanCommitted(
      title: 'fixed',
      at: yesterday,
      schedule: PlanSchedule.daily,
    ))!;
    final past = app
        .plansOn(yesterday)
        .singleWhere((p) => p.seriesId == root.id);
    final next = app.plansOn(day).singleWhere((p) => p.seriesId == root.id);

    Future<bool> commit(
      List<PlanEntry> entries,
      OlderPlanBatchAction action, {
      String? activePlanId,
    }) => app.commitOlderPlanBatch(
      expected: entries,
      action: action,
      scopeDay: day,
      now: now,
      activePlanId: activePlanId,
    );
    expect(
      await commit([older, today], OlderPlanBatchAction.complete),
      isFalse,
    );
    expect(
      await commit(
        [older, other],
        OlderPlanBatchAction.complete,
        activePlanId: other.id,
      ),
      isFalse,
    );
    expect(await commit([past, older], OlderPlanBatchAction.skip), isFalse);
    expect(app.planById(older.id)?.status, PlanStatus.pending);
    expect(app.planById(other.id)?.status, PlanStatus.pending);
    expect(app.planById(past.id)?.skipped, isFalse);

    expect(await commit([past], OlderPlanBatchAction.skip), isTrue);
    expect(app.planById(past.id), isNull);
    expect(app.planById(next.id)?.status, PlanStatus.pending);
    await repo.reload();
    final savedSkip = repo.findById(past.id)!;
    expect(savedSkip.skipped, isTrue);
    expect(savedSkip.status, PlanStatus.pending);
    expect(savedSkip.seriesId, root.id);
    expect(await commit([older, other], OlderPlanBatchAction.complete), isTrue);
    await repo.reload();
    expect(repo.findById(older.id)?.status, PlanStatus.completed);
    expect(repo.findById(other.id)?.status, PlanStatus.completed);
    expect(repo.findById(today.id)?.status, PlanStatus.pending);
    expect(await commit([older], OlderPlanBatchAction.abandon), isFalse);
    expect(repo.findById(older.id)?.status, PlanStatus.completed);
  }, skip: !Platform.isWindows);

  testWidgets(
    'Home older group is collapsed and cancelling confirmation changes nothing',
    (t) async {
      final app = _app();
      final older = app.createPlan(title: '过去计划 A', at: yesterday)!;
      final unrelated = app.createPlan(title: '今天计划 B', at: now)!;
      final copy = CopyController();
      addTearDown(copy.dispose);
      addTearDown(app.dispose);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1150, 770);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        CopyScope(
          controller: copy,
          child: AppScope(
            state: app,
            child: MaterialApp(
              home: Scaffold(body: HomePage(now: () => now)),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final open = find.byKey(const ValueKey('older-plan-batch-open'));
      expect(open, findsNothing);
      await t.tap(find.text('往期未完成 · 1'));
      await t.pumpAndSettle();
      expect(open, findsOneWidget);
      await t.tap(open);
      await t.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      expect(
        find.descendant(of: dialog, matching: find.text('本次范围：1 项')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.textContaining('过去计划 A')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.textContaining('今天计划 B')),
        findsNothing,
      );
      await t.tap(find.descendant(of: dialog, matching: find.text('取消')));
      await t.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(app.planById(older.id)?.status, PlanStatus.pending);
      expect(app.planById(unrelated.id)?.status, PlanStatus.pending);
      expect(t.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
    skip: !Platform.isWindows,
  );
}

AppState _app([SqlitePlanRepository? repo]) => AppState.withRepositories(
  taskRepository: InMemoryTaskRepository([]),
  noteRepository: InMemoryNoteRepository([]),
  planRepository: repo,
  now: day,
);
