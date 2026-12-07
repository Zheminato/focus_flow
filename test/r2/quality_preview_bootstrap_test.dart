import 'dart:io';

import 'package:focus_flow/app/preview_startup_failure.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/database/preview_preferences_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test(
    'preferences survive reopen without clearing unrelated app state',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'focusflow-quality-test-',
      );
      final path = '${folder.path}/isolated.sqlite';
      try {
        final first = await FocusFlowDatabase.open(
          factory: databaseFactoryFfi,
          path: path,
        );
        final writer = PreviewPreferencesStore(first);
        await first.writeValue(DatabaseKeys.activeTimer, 'fixture-timer');
        await writer.setValue('String', 'flutter.theme', 'dark');
        await writer.setValue('StringList', 'flutter.tags', ['work', 'focus']);
        await first.close();
        final second = await FocusFlowDatabase.open(
          factory: databaseFactoryFfi,
          path: path,
        );
        try {
          final reader = PreviewPreferencesStore(second);
          expect(await reader.getAll(), {
            'flutter.theme': 'dark',
            'flutter.tags': ['work', 'focus'],
          });
          await reader.clear();
          expect(await reader.getAll(), isEmpty);
          expect(
            await second.readValue(DatabaseKeys.activeTimer),
            'fixture-timer',
          );
        } finally {
          await second.close();
        }
      } finally {
        await folder.delete(recursive: true);
      }
    },
  );

  testWidgets('startup failure offers a read-only recovery path', (
    tester,
  ) async {
    await tester.pumpWidget(
      const PreviewStartupFailure(
        diagnosticCode: 'FF-R2-START:DatabaseException',
      ),
    );
    expect(find.text('FocusFlow 无法打开本地数据'), findsOneWidget);
    expect(find.text('复制诊断码'), findsOneWidget);
    expect(find.textContaining('不要删除原文件'), findsOneWidget);
  });
}
