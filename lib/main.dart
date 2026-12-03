import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/branding/launcher_brand.dart';
import 'app/copy/copy_provider.dart';
import 'app/state/app_state.dart';
import 'app/state/theme_controller.dart';
import 'data/backup/backup_service.dart';
import 'data/database/focus_flow_database.dart';
import 'data/database/legacy_migration.dart';
import 'data/repositories/focus_session_repository.dart';
import 'data/repositories/in_memory_focus_session_repository.dart';
import 'data/repositories/note_repository.dart';
import 'data/repositories/plan_repository.dart';
import 'data/repositories/plan_series_repository.dart';
import 'data/repositories/prefs_note_repository.dart';
import 'data/repositories/prefs_plan_repository.dart';
import 'data/repositories/prefs_task_repository.dart';
import 'data/repositories/prefs_timer_group_repository.dart';
import 'data/repositories/sqlite_focus_session_repository.dart';
import 'data/repositories/sqlite_note_repository.dart';
import 'data/repositories/sqlite_plan_repository.dart';
import 'data/repositories/sqlite_plan_series_repository.dart';
import 'data/repositories/sqlite_tag_repository.dart';
import 'data/repositories/sqlite_task_repository.dart';
import 'data/repositories/sqlite_timer_group_repository.dart';
import 'data/repositories/sqlite_timer_template_repository.dart';
import 'data/repositories/tag_repository.dart';
import 'data/repositories/task_repository.dart';
import 'data/repositories/timer_group_repository.dart';
import 'data/repositories/timer_template_repository.dart';
import 'data/seed/first_run_seed.dart';
import 'data/sync/sync_change_log.dart';
import 'data/sync/sync_store.dart';
import 'data/sync/webdav_config.dart';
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

  final DateTime now = DateTime.now();

  final CopyController copyController = CopyController();
  final ThemeController themeController = ThemeController();

  final FocusFlowDatabase database = await FocusFlowDatabase.open();
  final LegacyMigrationReport migration = await LegacyDataMigration.run(database);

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
  final TagRepository tagRepository;
  final TimerTemplateRepository templateRepository;
  final PlanSeriesRepository seriesRepository;
  SyncStore? syncStore;
  final WebDavConfig webDavConfig = await WebDavConfigStore().load();
  SyncChangeLog.deviceId = webDavConfig.deviceId;

  if (migration.failed) {
    // 回落期间不再自动塞演示数据：宁可空着，也不要让用户把示例当成真实数据
    taskRepository = await PrefsTaskRepository.load(seed: () => const <TaskItem>[]);
    noteRepository = await PrefsNoteRepository.load(seed: () => const <InboxNote>[]);
    planRepository = await PrefsPlanRepository.load(seed: () => const <PlanEntry>[]);
    groupRepository = await PrefsTimerGroupRepository.load(
      seed: () => const <TimerGroup>[],
    );
    // 旧版没有专注历史：回落期间统计为空，不会凭空造数据
    sessionRepository = InMemoryFocusSessionRepository();
    // 标签 / 模板 / 重复系列只在 SQLite 模式下持久化；
    // 回落期间给内存实现，保证界面能用、但不假装已经存下来了
    tagRepository = InMemoryTagRepository();
    templateRepository = InMemoryTimerTemplateRepository();
    seriesRepository = InMemoryPlanSeriesRepository();
  } else {
    final SqliteTaskRepository tasks = await SqliteTaskRepository.load(database);
    final SqlitePlanRepository plans = await SqlitePlanRepository.load(database);
    final SqliteNoteRepository notes = await SqliteNoteRepository.load(database);
    final SqliteTimerGroupRepository groups =
        await SqliteTimerGroupRepository.load(database);
    final SqliteTagRepository tags = await SqliteTagRepository.load(database);
    final SqliteTimerTemplateRepository templates =
        await SqliteTimerTemplateRepository.load(database);
    final SqlitePlanSeriesRepository series =
        await SqlitePlanSeriesRepository.load(database);
    taskRepository = tasks;
    planRepository = plans;
    noteRepository = notes;
    groupRepository = groups;
    tagRepository = tags;
    templateRepository = templates;
    seriesRepository = series;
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
      tags.flush(),
      templates.flush(),
      series.flush(),
      (sessionRepository as SqliteFocusSessionRepository).flush(),
    ]);
    syncStore = SyncStore(
      database: database,
      tasks: tasks,
      plans: plans,
      notes: notes,
      groups: groups,
      sessions: sessionRepository,
      tags: tags,
      planSeries: series,
      templates: templates,
    );
    await syncStore.bootstrap();
  }

  final AppState appState = AppState.withRepositories(
    taskRepository: taskRepository,
    noteRepository: noteRepository,
    planRepository: planRepository,
    timerGroupRepository: groupRepository,
    sessionRepository: sessionRepository,
    tagRepository: tagRepository,
    templateRepository: templateRepository,
    seriesRepository: seriesRepository,
    now: now,
  );

  // 把重复计划补齐到窗口内：升级上来的老库没有实例，进日历就该看得见
  appState.ensureDefaultPlanInstances();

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
        tags: tagRepository as SqliteTagRepository,
        templates: templateRepository as SqliteTimerTemplateRepository,
        series: seriesRepository as SqlitePlanSeriesRepository,
      ),
    );
  }

  await appState.loadGuideState(
    knownTaskIds: taskRepository.readAll().map((TaskItem task) => task.id),
  );

  runApp(
    FocusFlowApp(
      copyController: copyController,
      themeController: themeController,
      timerController: timerController,
      appState: appState,
    ),
  );
}
