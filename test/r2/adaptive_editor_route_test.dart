import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/theme/app_theme.dart';
import 'package:focus_flow/shared/widgets/adaptive_editor_route.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final size in const [Size(1280, 720), Size(800, 600), Size(720, 480)]) {
    testWidgets('Windows editor is centered, bounded and scrollable at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(
            Brightness.light,
            AppTheme.seedColor,
            desktop: true,
          ).copyWith(platform: TargetPlatform.windows),
          home: Scaffold(
            body: Builder(
              builder: (context) => OutlinedButton(
                onPressed: () async {
                  result = await showAdaptiveEditor<String>(
                    context: context,
                    builder: (editor) => SingleChildScrollView(
                      child: Column(
                        children: [
                          const Text('Edit synthetic plan'),
                          const SizedBox(height: 760),
                          FilledButton(
                            onPressed: () => Navigator.pop(editor, 'saved'),
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final frame = tester.getRect(
        find.byKey(const ValueKey('r2-desktop-editor-frame')),
      );
      expect(frame.width, 640);
      expect(frame.center.dx, size.width / 2);
      expect(frame.height, lessThanOrEqualTo(size.height - 48));
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('Save'),
        240,
        scrollable: find.byType(Scrollable),
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(result, 'saved');
      expect(find.byType(Dialog), findsNothing);
    });
  }

  testWidgets('mobile continues using the existing bottom sheet', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light.copyWith(platform: TargetPlatform.android),
        home: Scaffold(
          body: Builder(
            builder: (context) => OutlinedButton(
              onPressed: () => showAdaptiveEditor<void>(
                context: context,
                builder: (_) =>
                    const SizedBox(height: 200, child: Text('Form')),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byKey(const ValueKey('r2-desktop-editor-frame')), findsNothing);
  });

  testWidgets('Material UI renders date and time controls in Chinese', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                OutlinedButton(
                  onPressed: () => showDatePicker(
                    context: context,
                    firstDate: DateTime(2026),
                    initialDate: DateTime(2026, 12, 4),
                    lastDate: DateTime(2030),
                  ),
                  child: const Text('日期'),
                ),
                OutlinedButton(
                  onPressed: () => showTimePicker(
                    context: context,
                    initialTime: const TimeOfDay(hour: 18, minute: 0),
                  ),
                  child: const Text('时间'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('日期'));
    await tester.pumpAndSettle();
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('确定'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('时间'));
    await tester.pumpAndSettle();
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('确定'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
