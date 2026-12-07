import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:focus_flow/data/backup/backup_file_writer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('focus_flow/backup_destination');

  test(
    'confirmed Windows export replaces only with the full encoded backup',
    () async {
      final folder = await Directory.systemTemp.createTemp('focusflow-export-');
      final dest = File.fromUri(folder.uri.resolve('user-selected.json'));
      await dest.writeAsString('old synthetic backup');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'chooseJsonDestination');
        expect(call.arguments, 'proposal.json');
        expect(await dest.readAsString(), 'old synthetic backup');
        return dest.path;
      });
      try {
        final bytes = Uint8List.fromList(utf8.encode('{"notes":["模拟"]}'));
        final uri = await const BackupFileWriter().exportWindows(
          'proposal.json',
          bytes,
        );
        expect(uri, dest.uri);
        expect(await dest.readAsBytes(), bytes);
        expect(await folder.list().length, 1);
      } finally {
        messenger.setMockMethodCallHandler(channel, null);
        await dest.delete();
        await folder.delete();
      }
    },
  );

  test(
    'cancel leaves old export unchanged and writes no staging file',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'focusflow-export-cancel-',
      );
      final dest = File.fromUri(folder.uri.resolve('keep.json'));
      await dest.writeAsString('do not overwrite');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      try {
        final result = await const BackupFileWriter().exportWindows(
          'proposal.json',
          Uint8List(0),
        );
        expect(result, isNull);
        expect(await dest.readAsString(), 'do not overwrite');
        expect(await folder.list().length, 1);
      } finally {
        messenger.setMockMethodCallHandler(channel, null);
        await dest.delete();
        await folder.delete();
      }
    },
  );

  test('failed publication does not remove an existing directory', () async {
    final folder = await Directory.systemTemp.createTemp(
      'focusflow-export-failure-',
    );
    final directory = Directory.fromUri(folder.uri.resolve('existing.json'));
    await directory.create();
    final sentinel = File.fromUri(directory.uri.resolve('preserve.txt'));
    await sentinel.writeAsString('do not remove');
    try {
      await expectLater(
        const BackupFileWriter().writeToChosenFile(
          File(directory.path),
          Uint8List(7),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await sentinel.readAsString(), 'do not remove');
      expect(await folder.list().length, 1);
    } finally {
      await sentinel.delete();
      await directory.delete();
      await folder.delete();
    }
  });
}
