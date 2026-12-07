import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/copy/lazy_copy.dart';
import 'package:focus_flow/app/copy/minimal_copy.dart';
import 'package:focus_flow/app/copy/webdav_help_copy.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/repositories/in_memory_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/sync/webdav_config.dart';
import 'package:focus_flow/features/settings/presentation/webdav_sync_page.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';

import 'support/fake_clock.dart';

/// WebDAV 同步页：入口、未配置状态、必填校验与「重置」的真实语义。
///
/// 网络相关的行为由 webdav_client_v1_test.dart 用本机 HttpServer 覆盖，
/// 这里只看页面本身：没配置的时候不能假装配好了，也不会偷偷发包。
void main() {
  late TimerController timer;
  late AppState state;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // 安全存储是原生通道，测试里给它一个内存实现，避免抛 MissingPlugin。
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('focus_flow/secure'),
          (MethodCall call) async => switch (call.method) {
            'get' => null,
            'put' => true,
            'remove' => null,
            _ => null,
          },
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('focus_flow/secure'),
          null,
        );
  });

  Future<void> openSyncPage(WidgetTester tester) async {
    final DateTime now = DateTime(2026, 12, 2, 10);
    timer = TimerController(clock: FakeClock(now));
    state = AppState.withRepositories(
      now: now,
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      sessionRepository: InMemoryFocusSessionRepository(),
    );
    addTearDown(timer.dispose);
    addTearDown(state.dispose);

    tester.view.physicalSize = const Size(393, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      FocusFlowApp(timerController: timer, appState: state),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined).first);
    await tester.pumpAndSettle();
    // 设置在页面靠下的位置，先把入口滚进视口再点
    await tester.ensureVisible(find.text('WebDAV 同步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WebDAV 同步'));
    await tester.pumpAndSettle();
  }

  testWidgets('未配置时如实显示状态，并禁止同步', (WidgetTester tester) async {
    await openSyncPage(tester);

    expect(find.byType(WebDavSyncPage), findsOneWidget);
    // 三张卡：连接配置 / 同步方式 / 远端备份
    expect(find.text('连接配置'), findsOneWidget);
    // 状态：未配置 + 还没同步过
    expect(find.text('未配置'), findsWidgets);

    // 「立即同步」在没配置时必须是禁用的，点了也不该发请求
    final Finder syncNow = find.widgetWithText(FilledButton, '立即同步');
    expect(syncNow, findsOneWidget);
    expect(tester.widget<FilledButton>(syncNow).onPressed, isNull);

    // 后两张卡在首屏之外，滚过去再断言。
    // 页面里还有输入框等嵌套滚动容器，这里显式指定最外层的那个。
    final Finder pageScroll = find
        .descendant(
          of: find.byType(WebDavSyncPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('同步方式'),
      200,
      scrollable: pageScroll,
    );
    expect(find.text('同步方式'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('远端备份'),
      200,
      scrollable: pageScroll,
    );
    expect(find.text('远端备份'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('服务器地址为空时给出校验提示，不离开当前页', (
    WidgetTester tester,
  ) async {
    await openSyncPage(tester);

    await tester.tap(find.widgetWithText(FilledButton, '保存配置'));
    await tester.pumpAndSettle();

    expect(find.text('无法连接服务器，请检查地址和网络'), findsOneWidget);
    expect(find.byType(WebDavSyncPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('同步方式里的开关在未配置时不可用', (WidgetTester tester) async {
    await openSyncPage(tester);

    final Finder autoSync = find.widgetWithText(SwitchListTile, '自动同步');
    expect(autoSync, findsOneWidget);
    expect(tester.widget<SwitchListTile>(autoSync).onChanged, isNull);
    expect(tester.takeException(), isNull);
  });

  test('重置配置保留设备 ID，避免旧快照变成陌生设备', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final WebDavConfigStore store = WebDavConfigStore(
      channel: const MethodChannel('focus_flow/secure'),
    );
    final WebDavConfig original = await store.load();
    await store.save(
      original.copyWith(
        serverUrl: 'https://dav.example.com',
        username: 'me',
        autoSync: true,
        syncAppearance: true,
      ),
    );

    final WebDavConfig cleared = await store.clearCredentials();

    expect(cleared.deviceId, original.deviceId);
    expect(cleared.deviceName, original.deviceName);
    expect(cleared.serverUrl, isEmpty);
    expect(cleared.username, isEmpty);
    expect(cleared.autoSync, isFalse);
    expect(cleared.syncAppearance, isFalse);
    expect(cleared.isConfigured, isFalse);

    final WebDavConfig reloaded = await store.load();
    expect(reloaded.deviceId, original.deviceId);
    expect(reloaded.serverUrl, isEmpty);
  });


  testWidgets('配置教程能从页面直接打开，关掉回到原处', (WidgetTester tester) async {
    await openSyncPage(tester);

    await tester.tap(find.text('配置教程'));
    await tester.pumpAndSettle();

    expect(find.text('帮助'), findsOneWidget);
    expect(find.text('WebDAV 备份教程'), findsOneWidget);
    // 地址在两处出现（注册入口 + 服务器地址），用 findsWidgets 而不是硬找一个
    expect(find.textContaining('jianguoyun.com'), findsWidgets);
    // 最后一步和注意事项也得在，不能被截断
    expect(find.textContaining('换设备时'), findsOneWidget);
    expect(find.text('自动备份说明'), findsOneWidget);

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    expect(find.text('WebDAV 备份教程'), findsNothing);
    // 关掉弹窗还在同步页，输入框没被顶掉
    expect(find.text('连接配置'), findsOneWidget);
  });

  test('两套文案的教程步骤一一对应，没有空条目', () {
    // 教程是照着操作路径写的：两套风格的步骤数、注意事项数必须一致，
    // 否则其中一套就会少一步（比如漏掉「点保存配置」）。
    expect(kWebDavHelpLazy.steps.length, kWebDavHelpMinimal.steps.length);
    expect(kWebDavHelpLazy.notes.length, kWebDavHelpMinimal.notes.length);

    for (final WebDavHelpCopy help in <WebDavHelpCopy>[
      kWebDavHelpMinimal,
      kWebDavHelpLazy,
    ]) {
      expect(help.heading.trim(), isNotEmpty);
      expect(help.intro.trim(), isNotEmpty);
      expect(help.notesTitle.trim(), isNotEmpty);
      expect(help.footer.trim(), isNotEmpty);
      expect(help.entryLabel.trim(), isNotEmpty);
      for (final String step in help.steps) {
        expect(step.trim(), isNotEmpty);
      }
      for (final String note in help.notes) {
        expect(note.trim(), isNotEmpty);
      }
    }

    // 风格差异体现在语气上，步骤里的关键动作不能少
    for (final String keyword in <String>['安全选项', '应用密码', '保存配置', '立即备份']) {
      expect(
        kWebDavHelpMinimal.steps.any((String s) => s.contains(keyword)),
        isTrue,
        reason: '最少要提到 $keyword',
      );
      expect(
        kWebDavHelpLazy.steps.any((String s) => s.contains(keyword)),
        isTrue,
        reason: '摆烂版也要提到 $keyword',
      );
    }
    expect(MinimalCopy().webdavHelp.steps.length, kWebDavHelpMinimal.steps.length);
    expect(LazyCopy().webdavHelp.steps.length, kWebDavHelpLazy.steps.length);
  });
}
