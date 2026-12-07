import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:focus_flow/features/quick_record/r2/desktop_quick_record.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('focus_flow/quick_record');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('shortcut decode rejects invalid and OS-reserved shape', () {
    final defaults = DesktopQuickRecordShortcut.decode('{broken: true');
    expect(defaults.label, 'Ctrl+Alt+N');
    final updated = DesktopQuickRecordShortcut.decode(
      jsonEncode({'enabled': false, 'modifiers': 6, 'key': 0x73}),
    );
    expect(updated.enabled, isFalse);
    expect(updated.label, 'Ctrl+Shift+F4');
    expect(const DesktopQuickRecordShortcut(modifiers: 4).isValid, isFalse);
    expect(const DesktopQuickRecordShortcut(modifiers: 8).isValid, isFalse);
    expect(const DesktopQuickRecordShortcut(key: 0x70).label, 'Ctrl+Alt+F1');
  });

  test('config persists only accepted registrations and disabling releases binding', () async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final seen = <Map<Object?, Object?>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final values = Map<Object?, Object?>.from(call.arguments as Map);
      seen.add(values);
      return values['key'] != 0x58;
    });
    final changed = const DesktopQuickRecordShortcut().copyWith(
      key: 0x53,
      modifiers:
          DesktopQuickRecordShortcut.control | DesktopQuickRecordShortcut.shift,
    );
    expect(
      await DesktopQuickRecord.saveShortcut(changed),
      QuickRecordConfigResult.applied,
    );
    expect((await DesktopQuickRecordShortcut.read()).label, 'Ctrl+Shift+S');
    expect(
      await DesktopQuickRecord.saveShortcut(changed.copyWith(key: 0x58)),
      QuickRecordConfigResult.unavailable,
    );
    expect((await DesktopQuickRecordShortcut.read()).label, 'Ctrl+Shift+S');
    expect(
      await DesktopQuickRecord.saveShortcut(changed.copyWith(enabled: false)),
      QuickRecordConfigResult.applied,
    );
    final retained = await DesktopQuickRecordShortcut.read();
    expect(retained.enabled, isFalse);
    expect(retained.label, 'Ctrl+Shift+S');
    expect(seen.last['enabled'], isFalse);
  });
}
