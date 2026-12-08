import 'features/quick_record/r2/desktop_quick_record.dart';
import 'features/quick_record/r2/desktop_window_lifecycle.dart';
import 'features/reminders/r2/reminder_runner.dart';
import 'features/reminders/r2/notice_ledger.dart';

import 'dart:io';

import 'data/r2/data_baseline.dart';
import 'features/date_events/r2/date_event_repository.dart';
import 'features/search/r2/search_history_store.dart';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'app/preview_startup_failure.dart';
import 'data/database/preview_preferences_store.dart';

import 'app/app.dart';
import 'app/r2_preview_profile.dart';
import 'app/branding/launcher_brand.dart';
import 'app/navigation/desktop_app_control.dart';
import 'app/copy/copy_provider.dart';
import 'app/state/app_state.dart';
import 'app/state/appearance_backup.dart';
import 'app/state/theme_controller.dart';
import 'data/backup/backup_service.dart';
import 'data/database/focus_flow_database.dart';
import 'data/database/legacy_migration.dart';
import 'data/repositories/focus_session_repository.dart';
import 'data/repositories/in_memory_focus_session_repository.dart';
import 'data/repositories/note_repository.dart';
import 'data/repositories/plan_repository.dart';
import 'data/repositories/prefs_note_repository.dart';
import 'data/repositories/prefs_plan_repository.dart';
import 'data/repositories/prefs_task_repository.dart';
import 'data/repositories/prefs_timer_group_repository.dart';
import 'data/repositories/sqlite_focus_session_repository.dart';
import 'data/repositories/sqlite_note_repository.dart';
import 'data/repositories/sqlite_plan_repository.dart';
import 'data/repositories/sqlite_task_repository.dart';
import 'data/repositories/sqlite_timer_group_repository.dart';
import 'data/repositories/task_repository.dart';
import 'data/repositories/timer_group_repository.dart';
import 'data/seed/first_run_seed.dart';
import 'data/sync/sync_change_log.dart';
import 'data/sync/sync_store.dart';
import 'data/sync/webdav_config.dart';
import 'features/mcp/focus_flow_mcp_tools.dart';
import 'features/mcp/local_mcp_settings.dart';
import 'features/timer/application/timer_controller.dart';
import 'features/timer/data/sqlite_timer_state_store.dart';
import 'features/timer/data/timer_state_store.dart';
import 'shared/models/inbox_note.dart';
import 'shared/models/plan_entry.dart';
import 'shared/models/task_item.dart';
import 'shared/models/timer_group.dart';

/// FocusFlow 应用入口。
///
/// 启动顺序：
/// 1. 打开 SQLite，必要时把 V0.4.0 的 SharedPreferences 数据搬进来；
/// 2. 读本地偏好（主题、文案风格）与上一次没走完的计时；
/// 3. 装配仓储，全新安装只写一个示例计时集；
/// 4. 读引导状态（老用户不再看到引导）；
/// 5. 全部读完再 `runApp`，避免「先闪默认风格 / 先看空列表再跳数据」。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await _start();
  } catch (error) {
    if (!hasWindowsR2) rethrow;
    final diagnosticCode = 'FF-START:${error.runtimeType}';
    debugPrint(diagnosticCode);
    runApp(PreviewStartupFailure(diagnosticCode: diagnosticCode));
  }
}

Future<void> _start() async {
  if (Platform.isWindows &&
      Platform.environment['FOCUSFLOW_TEST_MODE'] == '1') {
    if ((Platform.environment['FOCUSFLOW_DATA_DIR'] ?? '').isEmpty) {
      throw StateError('Isolated smoke test requires a data directory.');
    }
    if (!hasWindowsR2) {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    }
  }

  final DateTime now = DateTime.now();

  final CopyController copyController = CopyController();
  final ThemeController themeController = ThemeController();

  final FocusFlowDatabase database = await FocusFlowDatabase.open();
  if (hasWindowsR2) {
    SharedPreferencesStorePlatform.instance = PreviewPreferencesStore(database);
  }
  final LegacyMigrationReport migration = await LegacyDataMigration.run(
    database,
  );

  // 迁移失败时回落到旧存储：数据还在 SharedPreferences 里，先把这一版用起来，
  // 不因为一次迁移异常就让用户看到空列表（原始 JSON 一条都不会动）。
  final TimerController timerController = TimerController(
    store: migration.failed
        ? PrefsTimerStateStore()
        : SqliteTimerStateStore(database),
  );

  // 偏好与计时恢复互不依赖，并行读
  await Future.wait(<Future<void>>[
    copyController.load(),
    themeController.load(),
    timerController.restore(),
  ]);

  // 让桌面入口（名称 + 图标）与保存的文案风格保持一致。
  // 只在不一致时才动系统状态；失败不影响启动。
  await LauncherBrandService().sync(copyController.style);

  final TaskRepository taskRepository;
  final NoteRepository noteRepository;
  final PlanRepository planRepository;
  final TimerGroupRepository groupRepository;
  final FocusSessionRepository sessionRepository;
  SyncStore? syncStore;
  final WebDavConfig webDavConfig = await WebDavConfigStore().load();
  SyncChangeLog.deviceId = webDavConfig.deviceId;

  if (migration.failed) {
    // 回落期间不再自动塞演示数据：宁可空着，也不要让用户把示例当成真实数据
    taskRepository = await PrefsTaskRepository.load(
      seed: () => const <TaskItem>[],
    );
    noteRepository = await PrefsNoteRepository.load(
      seed: () => const <InboxNote>[],
    );
    planRepository = await PrefsPlanRepository.load(
      seed: () => const <PlanEntry>[],
    );
    groupRepository = await PrefsTimerGroupRepository.load(
      seed: () => const <TimerGroup>[],
    );
    // 旧版没有专注历史：回落期间统计为空，不会凭空造数据
    sessionRepository = InMemoryFocusSessionRepository();
  } else {
    final SqliteTaskRepository tasks = await SqliteTaskRepository.load(
      database,
    );
    final SqlitePlanRepository plans = await SqlitePlanRepository.load(
      database,
    );
    final SqliteNoteRepository notes = await SqliteNoteRepository.load(
      database,
    );
    final SqliteTimerGroupRepository groups =
        await SqliteTimerGroupRepository.load(database);
    taskRepository = tasks;
    planRepository = plans;
    noteRepository = notes;
    groupRepository = groups;
    sessionRepository = await SqliteFocusSessionRepository.load(database);
    await FirstRunSeeder.seedIfNeeded(
      database: database,
      tasks: tasks,
      plans: plans,
      notes: notes,
      groups: groups,
    );
    await Future.wait(<Future<void>>[
      tasks.flush(),
      plans.flush(),
      notes.flush(),
      groups.flush(),
      (sessionRepository as SqliteFocusSessionRepository).flush(),
    ]);
    syncStore = SyncStore(
      database: database,
      tasks: tasks,
      plans: plans,
      notes: notes,
      groups: groups,
      sessions: sessionRepository,
      wireVersion: isR2Preview ? 2 : 1,
    );
    await syncStore.bootstrap();
  }

  final AppState appState = AppState.withRepositories(
    taskRepository: taskRepository,
    noteRepository: noteRepository,
    planRepository: planRepository,
    timerGroupRepository: groupRepository,
    sessionRepository: sessionRepository,
    now: now,
  );

  // 数据管理只在 SQLite 正常工作时可用：回落期间数据在 SharedPreferences，
  // 给一个「导出 / 删除」按钮反而可能让人以为数据已经没了。
  if (!migration.failed) {
    appState.attachSyncStore(syncStore!);
    appState.attachBackupService(
      BackupService(
        database: database,
        tasks: taskRepository as SqliteTaskRepository,
        plans: planRepository as SqlitePlanRepository,
        notes: noteRepository as SqliteNoteRepository,
        groups: groupRepository as SqliteTimerGroupRepository,
        sessions: sessionRepository as SqliteFocusSessionRepository,
        timerStore: SqliteTimerStateStore(database),
        r2: isR2Preview,
        writeRestorePreferences: hasWindowsR2
            ? AppearanceBackup.writeInPreviewRestore
            : null,
      ),
    );
  }

  await appState.loadGuideState(
    knownTaskIds: taskRepository.readAll().map((TaskItem task) => task.id),
  );

  R2DateEventRepository? dateEvents;
  R2ReminderRunner? reminderRunner;
  // The original package/worktree never receives the isolated R2 schema.
  if (isR2Preview && !migration.failed) {
    await migrateR2Baseline(database.db);
    dateEvents = R2DateEventRepository(database.db, syncV2: true);
    await dateEvents.seedSync();
    if (Platform.isWindows) {
      final ledger = R2NoticeLedger(database.db);
      await ledger.ensure();
      reminderRunner = R2ReminderRunner(appState, dateEvents, ledger);
      await DesktopQuickRecord.register(appState);
      await DesktopWindowLifecycle.restore();
    }
  }

  // The native store owns the token ACL and per-profile opt-in state.
  DesktopAppControl? control;
  LocalMcpSettingsController? mcpSettings;
  if (hasWindowsR2 && !migration.failed) {
    final candidate = DesktopAppControl(themeController, copyController);
    control = candidate;
    mcpSettings = LocalMcpSettingsController(const WindowsMcpSettingsStore(), (
      token,
    ) async {
      final service = await startFocusFlowMcpBridge(
        token: token,
        appState: appState,
        timerController: timerController,
        database: database,
        tasks: taskRepository as SqliteTaskRepository,
        plans: planRepository as SqlitePlanRepository,
        notes: noteRepository as SqliteNoteRepository,
        groups: groupRepository as SqliteTimerGroupRepository,
        sessions: sessionRepository as SqliteFocusSessionRepository,
        confirm: candidate.confirm,
        uiTools: candidate.tools,
        enableR2Search: isR2Preview,
        // Only an isolated preview may use a separate test port.
        listenPort: isWindowsR2Preview
            ? (int.tryParse(
                        Platform.environment['FOCUSFLOW_TEST_MCP_PORT'] ?? '',
                      ) ??
                      43541)
                  .clamp(1024, 65535)
            : 43541,
      );
      return service.close;
    });
    await mcpSettings.initialize(
      legacyShortcut: Platform.environment['FOCUSFLOW_MCP_CLI_OVERRIDE'] == '1',
    );
  }

  final app = FocusFlowApp(
    dateEvents: dateEvents,
    searchHistoryStore: isR2Preview && !migration.failed
        ? SearchHistoryStore(database)
        : null,
    reminders: reminderRunner,
    timerController: timerController,
    themeController: themeController,
    appState: appState,
    copyController: copyController,
    desktopControl: control,
  );
  runApp(
    mcpSettings == null
        ? app
        : LocalMcpScope(controller: mcpSettings, child: app),
  );
}
