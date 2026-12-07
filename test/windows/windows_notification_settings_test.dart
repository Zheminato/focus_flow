import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/settings/presentation/widgets/windows_notification_settings.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const channel = MethodChannel('focus_flow/plan_notice');
  final messenger = TestWidgetsFlutterBinding
      .ensureInitialized()
      .defaultBinaryMessenger;

  Widget harness() => const MaterialApp(
    home: Scaffold(body: WindowsNotificationSettings()),
  );

  testWidgets('opens only after activation and prevents duplicate requests', (
    tester,
  ) async {
    final request = Completer<bool>();
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      return request.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(harness());
    final action = find.widgetWithText(OutlinedButton, '打开 Windows 通知设置');
    expect(calls, isEmpty);
    expect(find.textContaining('完全退出后不发送'), findsOneWidget);
    await tester.tap(action);
    await tester.pump();
    expect(calls.map((call) => call.method), ['openSystemSettings']);
    expect(calls.single.arguments, isNull);
    expect(tester.widget<OutlinedButton>(action).onPressed, isNull);
    request.complete(true);
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(action).onPressed, isNotNull);
    expect(find.textContaining('无法打开系统设置'), findsNothing);
  });

  testWidgets('system launch failure gives a manual path and allows retry', (
    tester,
  ) async {
    var attempts = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      attempts++;
      if (attempts == 1) return false;
      if (attempts == 2) throw PlatformException(code: 'unavailable');
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(harness());
    final action = find.widgetWithText(OutlinedButton, '打开 Windows 通知设置');
    for (var i = 0; i < 2; i++) {
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.textContaining('Windows 设置 → 系统 → 通知'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(action).onPressed, isNotNull);
    }
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(attempts, 3);
    expect(find.textContaining('无法打开系统设置'), findsNothing);
  });
}