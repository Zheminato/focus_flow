import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/settings/presentation/widgets/windows_update_card.dart';
import 'package:focus_flow/features/settings/update/windows_update_service.dart';

final _hash = List.filled(64, 'a').join();

WindowsUpdate _update(WindowsPackageKind kind) {
  const tag = 'windows-v2.0.0';
  final name = 'FocusFlow-2.0.0-Windows-x64-${kind.suffix}';
  return selectWindowsUpdate(
    [
      {
        'tag_name': tag,
        'draft': false,
        'prerelease': false,
        'assets': [
          {
            'name': name,
            'state': 'uploaded',
            'size': 12,
            'digest': 'sha256:$_hash',
            'browser_download_url':
                'https://github.com/Zheminato/focus_flow/releases/download/$tag/$name',
          },
        ],
      },
    ],
    '1.0.0',
    kind,
  )!;
}

class _FakeService extends WindowsUpdateService {
  final checkResult = Completer<WindowsUpdate?>();
  int downloads = 0;

  @override
  Future<WindowsUpdate?> check(String installed, WindowsPackageKind package) =>
      checkResult.future;

  @override
  Future<File> download(WindowsUpdate update) async {
    downloads++;
    return File('C:/isolated-fixture/${update.name}');
  }
}

Future<void> _start(
  WidgetTester tester,
  _FakeService service,
  WindowsPackageKind kind,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: WindowsUpdateCard(
          service: service,
          detectPackage: () async => kind,
        ),
      ),
    ),
  );
  await tester.tap(find.text('检查更新'));
  await tester.pump();
}

void main() {
  testWidgets('check reports busy and then already up to date', (tester) async {
    final service = _FakeService();
    await _start(tester, service, WindowsPackageKind.setup);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    service.checkResult.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('当前已是最新 Windows 正式版。'), findsOneWidget);
    expect(find.text('下载并校验'), findsNothing);
  });

  testWidgets('network error is visible and the check button is usable again', (
    tester,
  ) async {
    final service = _FakeService();
    await _start(tester, service, WindowsPackageKind.setup);
    service.checkResult.completeError(const WindowsUpdateException('模拟错误'));
    await tester.pumpAndSettle();
    expect(find.text('模拟错误'), findsOneWidget);
    expect(find.text('打开 GitHub Windows 发行页'), findsOneWidget);
    final button = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '检查更新'),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('setup downloads only on request and confirms before launch', (
    tester,
  ) async {
    final service = _FakeService();
    await _start(tester, service, WindowsPackageKind.setup);
    service.checkResult.complete(_update(WindowsPackageKind.setup));
    await tester.pumpAndSettle();
    expect(service.downloads, 0);
    expect(find.text('安装更新'), findsNothing);
    await tester.tap(find.text('下载并校验'));
    await tester.pumpAndSettle();
    expect(service.downloads, 1);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('安装更新'));
    await tester.pumpAndSettle();
    expect(find.text('运行 FocusFlow 安装程序？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('portable handoff offers a directory, not an installer', (
    tester,
  ) async {
    final service = _FakeService();
    await _start(tester, service, WindowsPackageKind.portable);
    service.checkResult.complete(_update(WindowsPackageKind.portable));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下载并校验'));
    await tester.pumpAndSettle();
    expect(find.text('打开下载目录'), findsOneWidget);
    expect(find.text('安装更新'), findsNothing);
  });
}
