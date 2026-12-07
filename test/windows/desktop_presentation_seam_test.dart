import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/copy/app_copy_style.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/app/theme/app_theme.dart';
import 'package:focus_flow/shared/widgets/desktop_caption_sync.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Windows shell preserves sidebar settings without duplicating it',
    (tester) async {
      final original = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 720);
      SharedPreferences.setMockInitialValues({});
      final app = AppState.demo();
      final copy = CopyController();
      addTearDown(copy.dispose);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final captions = <Map<Object?, Object?>>[];
      messenger.setMockMethodCallHandler(DesktopCaptionSync.channel, (
        call,
      ) async {
        captions.add(Map<Object?, Object?>.of(call.arguments as Map));
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          DesktopCaptionSync.channel,
          null,
        ),
      );
      try {
        await tester.pumpWidget(
          FocusFlowApp(appState: app, copyController: copy),
        );
        await tester.pumpAndSettle();

        expect(find.byType(FloatingNavBar), findsNothing);
        expect(find.text('坐看云起时').hitTestable(), findsOneWidget);
        expect(captions.last['title'], 'FocusFlow R2 · 坐看云起时');
        expect(captions.last['playful'], isFalse);
        await copy.setStyle(AppCopyStyle.lazy);
        await tester.pumpAndSettle();
        expect(find.text('专注不了一点').hitTestable(), findsOneWidget);
        expect(captions.last['title'], 'FocusFlow R2 · 专注不了一点');
        expect(captions.last['playful'], isTrue);
        final settings = find.byIcon(Icons.settings_outlined).hitTestable();
        expect(settings, findsOneWidget);
        await tester.tap(settings);
        await tester.pumpAndSettle();
        expect(find.text('设置').hitTestable(), findsWidgets);
        final professionalOption = find.text('简约理性').hitTestable();
        expect(professionalOption, findsOneWidget);
        await tester.tap(professionalOption);
        await tester.pumpAndSettle();
        expect(copy.style, AppCopyStyle.minimal);
        expect(captions.last['title'], 'FocusFlow R2 · 坐看云起时');
        expect(find.textContaining('程序文件和现有快捷方式的图标不变'), findsOneWidget);
        expect(find.textContaining('没换成'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        app.dispose();
        tester.view.reset();
        debugDefaultTargetPlatformOverride = original;
      }
    },
  );

  testWidgets('caption forwards only effective brand or palette changes', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(DesktopCaptionSync.channel, (
      call,
    ) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () =>
          messenger.setMockMethodCallHandler(DesktopCaptionSync.channel, null),
    );
    Future<void> render(String title, Brightness brightness) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(brightness, AppTheme.seedColor, desktop: true),
          home: DesktopCaptionSync(
            title: title,
            brightness: brightness,
            playful: brightness == Brightness.dark,
            child: const Scaffold(body: Text('Desktop')),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await render('FocusFlow R2 · 品牌一', Brightness.light);
    await render('FocusFlow R2 · 品牌一', Brightness.light);
    await render('FocusFlow R2 · 品牌二', Brightness.dark);
    expect(calls.map((call) => call.method), [
      'setAppearance',
      'setAppearance',
    ]);
    expect(calls.first.arguments, {
      'title': 'FocusFlow R2 · 品牌一',
      'dark': false,
      'playful': false,
      'background': 0xf4f5f7,
      'foreground': 0x252a32,
    });
    expect(calls.last.arguments, {
      'title': 'FocusFlow R2 · 品牌二',
      'dark': true,
      'playful': true,
      'background': 0x20242b,
      'foreground': 0xe9edf3,
    });
  });
}
