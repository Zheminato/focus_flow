import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';

void main() {
  test(
    'Windows desktop opens SQLite and retains writes across reopen',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'focusflow-windows-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final String path =
          '${directory.path}${Platform.pathSeparator}focus_flow.db';
      final FocusFlowDatabase first = await FocusFlowDatabase.open(path: path);
      try {
        await first.writeValue('desktop_smoke', 'persisted');
      } finally {
        await first.close();
      }
      final FocusFlowDatabase reopened = await FocusFlowDatabase.open(
        path: path,
      );
      try {
        expect(await reopened.readValue('desktop_smoke'), 'persisted');
      } finally {
        await reopened.close();
      }
    },
    skip: !Platform.isWindows,
  );
}
