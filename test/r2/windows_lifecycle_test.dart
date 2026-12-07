import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:focus_flow/features/quick_record/r2/desktop_window_lifecycle_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focus_flow/features/quick_record/r2/desktop_window_lifecycle.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('focus_flow/windows_lifecycle');

  test('default is exit, explicit close-to-tray survives restart, and native denial leaves prefs unchanged', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({});
    final observed = <bool>[];
    var accept = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'configureCloseToTray');
      observed.add(call.arguments as bool);
      return accept;
    });

    expect(await DesktopWindowLifecycle.closeToTrayEnabled(), isFalse);
    expect(await DesktopWindowLifecycle.restore(), isTrue);
    expect(observed, [false]);
    expect(await DesktopWindowLifecycle.saveCloseToTray(true), isTrue);
    expect(await DesktopWindowLifecycle.restore(), isTrue);
    expect(observed, [false, true, true]);

    accept = false;
    expect(await DesktopWindowLifecycle.saveCloseToTray(false), isFalse);
    expect(await DesktopWindowLifecycle.closeToTrayEnabled(), isTrue);
    accept = true;
    expect(await DesktopWindowLifecycle.saveCloseToTray(false), isTrue);
    expect(await DesktopWindowLifecycle.closeToTrayEnabled(), isFalse);
    expect(observed.last, isFalse);
  });

  test('login startup queries before writes and surfaces native state without prefs', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({});
    String fakeEntry = 'disabled';
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'previewLoginStartupStatus') {
        expect(call.arguments, isNull);
        return fakeEntry;
      }
      expect(call.method, 'configurePreviewLoginStartup');
      if (fakeEntry == 'conflict') return fakeEntry;
      fakeEntry = (call.arguments as bool) ? 'enabled' : 'disabled';
      return fakeEntry;
    });

    expect(
      await DesktopWindowLifecycle.loginStartupStatus(),
      PreviewLoginStartupState.disabled,
    );
    expect(calls, ['previewLoginStartupStatus']);
    expect(
      await DesktopWindowLifecycle.saveLoginStartup(true),
      PreviewLoginStartupState.enabled,
    );
    expect(
      await DesktopWindowLifecycle.loginStartupStatus(),
      PreviewLoginStartupState.enabled,
    );
    expect(
      await DesktopWindowLifecycle.saveLoginStartup(false),
      PreviewLoginStartupState.disabled,
    );
    fakeEntry = 'conflict';
    expect(
      await DesktopWindowLifecycle.saveLoginStartup(false),
      PreviewLoginStartupState.conflict,
    );
    expect(
      await DesktopWindowLifecycle.saveLoginStartup(true),
      PreviewLoginStartupState.conflict,
    );
    expect(fakeEntry, 'conflict');
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  test(
    'unavailable native startup service is never presented as disabled',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'registry_denied');
      });
      expect(
        await DesktopWindowLifecycle.loginStartupStatus(),
        PreviewLoginStartupState.unavailable,
      );
      expect(
        await DesktopWindowLifecycle.saveLoginStartup(true),
        PreviewLoginStartupState.unavailable,
      );
    },
  );

  testWidgets('Windows startup switch keeps verified state on denial', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final attempted = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'previewLoginStartupStatus') return 'enabled';
      expect(call.method, 'configurePreviewLoginStartup');
      attempted.add(call.arguments as bool);
      if (attempted.length == 1) return 'unavailable';
      return 'conflict';
    });
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DesktopWindowLifecycleSettings())),
    );
    await tester.pumpAndSettle();

    final tile = find.byKey(const ValueKey('r2-windows-login-startup'));
    expect(attempted, isEmpty);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(attempted, [false]);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    expect(find.textContaining('未能保存'), findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(attempted, [false, false]);
    expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);
    expect(find.textContaining('未覆盖或删除'), findsOneWidget);
  });
}
