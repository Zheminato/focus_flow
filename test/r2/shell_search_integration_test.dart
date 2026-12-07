import 'dart:io';

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/r2/data_baseline.dart';
import 'package:focus_flow/features/date_events/r2/date_event.dart';
import 'package:focus_flow/features/date_events/r2/date_event_repository.dart';
import 'package:focus_flow/features/search/r2/search_history_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'R2 shell Ctrl+F opens and locates a persisted exact date event',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      late Directory directory;
      late FocusFlowDatabase db;
      late R2DateEventRepository repository;
      await tester.runAsync(() async {
        directory = await Directory.systemTemp.createTemp('r2-search-shell-');
        db = await FocusFlowDatabase.open(
          path: directory.path + '/isolated.db',
        );
        await migrateR2Baseline(db.db);
        repository = R2DateEventRepository(db.db);
        await repository.create(
          R2DateEvent(
            id: 'search-to-editor',
            title: '专用搜索倒数日',
            note: '示例短词青松',
            originalDay: R2CivilDate(2026, 12, 24),
            kind: R2DateEventKind.countdown,
          ),
        );
      });
      addTearDown(() async {
        await db.close();
        final root = await Directory.systemTemp.resolveSymbolicLinks();
        final resolved = Directory(await directory.resolveSymbolicLinks());
        if (resolved.parent.path == root &&
            resolved.uri.pathSegments
                .where((part) => part.isNotEmpty)
                .last
                .startsWith('r2-search-shell-')) {
          await resolved.delete(recursive: true);
        }
      });
      Future<void> until(Finder target) async {
        for (var i = 0; i < 48; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          if (target.evaluate().isNotEmpty) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        expect(target, findsWidgets);
      }

      await tester.runAsync(
        () => tester.pumpWidget(
          FocusFlowApp(
            dateEvents: repository,
            searchHistoryStore: SearchHistoryStore(db),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('r2-search-button')), findsOneWidget);
      await tester.runAsync(() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      });
      final search = find.byKey(const ValueKey('focusflow-search-input'));
      await until(search);
      await tester.enterText(search, '青松');
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('专用搜索倒数日'));
        await tester.pump();
      });
      final titleField = find.byKey(const ValueKey('r2-date-title'));
      await until(titleField);
      expect(
        tester.widget<TextFormField>(titleField).controller?.text,
        '专用搜索倒数日',
      );
      await tester.pumpAndSettle();
      expect(search, findsNothing);
      await tester.runAsync(() async {
        final history = await SearchHistoryStore(db).load();
        expect(history.recent.single.id, 'search-to-editor');
      });
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    skip: !Platform.isWindows,
  );
}
