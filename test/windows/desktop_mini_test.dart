import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/application/timer_scope.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/features/timer/domain/timer_status.dart';
import 'package:focus_flow/features/timer/presentation/widgets/desktop_mini_frame.dart';

void main() {
  testWidgets(
    'native mini leaves main view mounted and controls the same timer',
    (t) async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('focus_flow/desktop_mini');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
      });
      final timer = TimerController();
      timer.selectMode(TimerMode.pomodoro);
      timer.start();
      final startedAt = timer.state.startedAt;
      Future<void> native(String method) async {
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall(method)),
          null,
        );
        await t.pump();
      }

      await t.pumpWidget(
        TimerScope(
          controller: timer,
          child: MaterialApp(
            builder: (context, child) => DesktopMiniFrame(child: child!),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => DesktopMiniFrame.open(context),
                  child: const Text('main-view'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('main-view'));
      await t.pump();
      expect(find.text('main-view'), findsOneWidget);
      expect(timer.state.startedAt, startedAt);
      expect(calls.first.method, 'show');
      await native('toggle');
      expect(timer.status, TimerStatus.paused);
      expect((calls.last.arguments as Map)['toggle'], '继续');
      await native('toggle');
      expect(timer.status, TimerStatus.running);
      await native('closed');
      expect(timer.status, TimerStatus.running);
      expect(find.text('main-view'), findsOneWidget);
      final before = calls.length;
      timer.pause();
      await t.pump();
      expect(calls.length, before);
      await t.pumpWidget(const SizedBox.shrink());
      timer.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    },
  );
}
