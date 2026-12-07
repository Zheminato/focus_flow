import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/app/navigation/main_shell.dart';
import 'package:focus_flow/app/state/app_scope.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_note_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/home/presentation/home_page.dart';
import 'package:focus_flow/features/plans/presentation/widgets/planner_interactions.dart';
import 'package:focus_flow/features/quick_record/r2/quick_record_plan_session.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/quadrant.dart';

void main() {
  testWidgets(
    'five R2 entry paths save identical time fields and optional classifications',
    (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({});
      const phrase =
          '\u660e\u592916:00\u6574\u7406\u5408\u6210\u8d44\u6599\uff0c\u622a\u6b62\u540e\u592912:00';
      const title = '\u6574\u7406\u5408\u6210\u8d44\u6599';
      const rawKey = ValueKey('intake-raw');
      const commitKey = ValueKey('intake-commit');
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1350, 960);
      addTearDown(t.view.reset);
      final day = DateUtils.dateOnly(DateTime.now());
      final schedule = DateTime(day.year, day.month, day.day + 1, 16);
      final deadline = DateTime(day.year, day.month, day.day + 2, 12);
      final fixture = (await t.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('ff-final-intake-');
        final db = await FocusFlowDatabase.open(path: '${dir.path}/fixture.db');
        final app = AppState.withRepositories(
          taskRepository: InMemoryTaskRepository(),
          noteRepository: await SqliteNoteRepository.load(db),
          planRepository: await SqlitePlanRepository.load(db),
          now: day,
        );
        addTearDown(() async {
          app.dispose();
          await db.close();
          await dir.delete(recursive: true);
        });
        return (app, db);
      }))!;
      final (app, db) = fixture;
      final copy = CopyController();
      addTearDown(copy.dispose);
      final contextKey = GlobalKey();
      Future<void> mount({bool home = false}) async {
        await t.pumpWidget(
          CopyScope(
            controller: copy,
            child: AppScope(
              state: app,
              child: MaterialApp(
                home: MainShellScope(
                  onSelect: (_) {},
                  child: Scaffold(
                    body: home ? const HomePage() : SizedBox(key: contextKey),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      final quadrantField = find.byKey(const ValueKey('intake-field-quadrant'));
      Future<void> pick(Quadrant category, {bool togglesMode = false}) async {
        if (quadrantField.evaluate().isEmpty) {
          final more = find.byKey(const ValueKey('intake-home-more'));
          await t.ensureVisible(more);
          await t.tap(more);
          await t.pumpAndSettle();
        }
        await t.ensureVisible(quadrantField);
        await t.tap(quadrantField);
        await t.pumpAndSettle();
        for (final v in Quadrant.values) {
          expect(
            find.byKey(ValueKey('intake-quadrant-${v.name}')),
            findsOneWidget,
          );
        }
        await t.tap(find.byKey(ValueKey('intake-quadrant-${category.name}')));
        await t.pumpAndSettle();
        if (togglesMode) {
          await t.tap(find.text('手动配置'));
          await t.pumpAndSettle();
          expect(
            find.descendant(
              of: quadrantField,
              matching: find.textContaining(category.label),
            ),
            findsOneWidget,
          );
          await t.tap(find.text('智能录入'));
          await t.pumpAndSettle();
        }
        expect(
          find.descendant(
            of: quadrantField,
            matching: find.textContaining(category.label),
          ),
          findsOneWidget,
        );
      }

      Future<void> typeAndCommit(
        int count, {
        required Quadrant category,
        bool mode = false,
      }) async {
        final raw = find.byKey(rawKey);
        if (raw.evaluate().isEmpty) {
          await t.tap(find.text('\u667a\u80fd\u5f55\u5165'));
          await t.pumpAndSettle();
        }
        await t.enterText(raw, phrase);
        await t.pumpAndSettle();
        await pick(category, togglesMode: mode);
        final commit = find.byKey(commitKey);
        await t.ensureVisible(commit);
        expect(t.widget<FilledButton>(commit).onPressed, isNotNull);
        await t.runAsync(() async {
          await t.tap(commit);
          final until = DateTime.now().add(const Duration(seconds: 4));
          while (await db.countRows('plans') != count &&
              DateTime.now().isBefore(until)) {
            await Future<void>.delayed(const Duration(milliseconds: 30));
          }
          expect(await db.countRows('plans'), count);
        });
        await t.pumpAndSettle();
      }

      await mount(home: true);
      await t.tap(find.byKey(const ValueKey('home-inline-toggle')));
      await t.pumpAndSettle();
      await typeAndCommit(1, category: Quadrant.urgentImportant, mode: true);

      await mount();
      unawaited(
        PlannerInteractions(contextKey.currentContext!).openEditor(day),
      );
      await t.pumpAndSettle();
      await typeAndCommit(2, category: Quadrant.urgentNotImportant);

      Future<void> closeEditor() async {
        final cancel = find.byKey(const ValueKey('intake-cancel'));
        if (cancel.evaluate().isNotEmpty) {
          await t.ensureVisible(cancel);
          await t.tap(cancel);
          await t.pumpAndSettle();
        }
      }

      await closeEditor();

      // This is the shared editor entry invoked by a calendar slot click.
      unawaited(
        PlannerInteractions(contextKey.currentContext!)
            .openEditor(schedule, initialAt: schedule),
      );
      await t.pumpAndSettle();
      await typeAndCommit(3, category: Quadrant.notUrgentNotImportant);
      await closeEditor();

      await t.runAsync(() async {
        app.addNote(phrase);
        for (var i = 0; i < 40 && await db.countRows('inbox_notes') != 1; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        expect(await db.countRows('inbox_notes'), 1);
      });
      unawaited(
        PlannerInteractions(contextKey.currentContext!)
            .openInboxPromotion(app.notes.single),
      );
      await t.pumpAndSettle();
      await typeAndCommit(4, category: Quadrant.unclassified);
      expect(app.notes, isEmpty);

      final quick = QuickRecordPlanSession(app, clock: () => day);
      await t.runAsync(() async {
        final view = await quick.handle(
          mode: 'plan',
          raw: phrase,
          schedule: '',
          confirmed: false,
        );
        expect(view['preview'], isTrue);
        expect(await db.countRows('plans'), 4);
        final saved = await quick.handle(
          mode: 'plan',
          raw: phrase,
          schedule: '',
          confirmed: true,
        );
        expect(saved['ok'], isTrue);
        expect(await db.countRows('plans'), 5);
        final reloaded = await SqlitePlanRepository.load(db);
        expect(
          reloaded.readAll().map((p) => p.quadrant),
          unorderedEquals(Quadrant.values),
        );
        expect(await db.countRows('inbox_notes'), 0);
      });

      final plans = app.plansOn(schedule);
      expect(plans.map((p) => p.id).toSet(), hasLength(5));
      for (final PlanEntry plan in plans) {
        expect(plan.title, title);
        expect(plan.at, schedule);
        expect(plan.deadline, deadline);
        expect(plan.deadlineHasTime, isTrue);
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
    skip: !PlannerInteractions.r2IntakeEnabled,
  );
}
