import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/backup/backup_format.dart';
import '../../data/backup/backup_service.dart';
import '../../data/repositories/focus_session_repository.dart';
import '../../data/repositories/in_memory_focus_session_repository.dart';
import '../../data/repositories/in_memory_note_repository.dart';
import '../../data/repositories/in_memory_plan_repository.dart';
import '../../data/repositories/in_memory_task_repository.dart';
import '../../data/repositories/in_memory_timer_group_repository.dart';
import '../../data/repositories/note_repository.dart';
import '../../data/repositories/plan_repository.dart';
import '../../data/repositories/plan_series_repository.dart';
import '../../data/repositories/tag_repository.dart';
import '../../data/repositories/task_repository.dart';
import '../../data/repositories/timer_group_repository.dart';
import '../../data/repositories/timer_template_repository.dart';
import '../../data/sync/sync_snapshot.dart';
import '../../data/sync/sync_store.dart';
import '../../features/notifications/plan_reminder_scheduler.dart';
import '../../features/plans/application/plan_query.dart';
import '../../features/plans/application/recurrence_service.dart';
import '../../features/quadrants/application/quadrant_plans.dart';
import '../../features/statistics/domain/focus_stats.dart';
import '../../features/tasks/application/task_query.dart';
import '../../features/timer/domain/timer_mode.dart';
import '../../shared/models/focus_session.dart';
import '../../shared/models/inbox_note.dart';
import '../../shared/models/plan_entry.dart';
import '../../shared/models/plan_series.dart';
import '../../shared/models/quadrant.dart';
import '../../shared/models/quadrant_range.dart';
import '../../shared/models/recurrence_rule.dart';
import '../../shared/models/sample_content.dart';
import '../../shared/models/tag.dart';
import '../../shared/models/task_item.dart';
import '../../shared/models/task_timer_config.dart';
import '../../shared/models/timer_group.dart';
import '../../shared/models/timer_template.dart';
import '../../shared/utils/random_id.dart';

/// 应用的轻量状态中心。
///
/// 说明：
/// - 使用 Flutter 原生的 [ChangeNotifier] + [InheritedNotifier]（见 `AppScope`），
///   不引入任何第三方状态管理库；
/// - 待办与收集箱的存取交给仓储接口（[TaskRepository] / [NoteRepository]），
///   本类只负责「业务规则 + 通知页面刷新」，不关心数据存在内存还是数据库；
/// - V0.3.0 装配的是内存实现，V0.4.0 接入 SQLite 时只替换构造函数里的实现，
///   页面层和本类的查询方法都不用改。
class AppState extends ChangeNotifier {
  AppState._(
    this.today,
    this._taskRepository,
    this._noteRepository,
    this._planRepository,
    this._groupRepository,
    this._sessionRepository,
    this._tagRepository,
    this._templateRepository,
    this._seriesRepository,
  ) {
    _recurrence = RecurrenceService(_planRepository, _seriesRepository);
  }

  /// 构造一份用于 UI 演示的模拟数据（内存仓储 + 演示数据）。
  ///
  /// 只给测试与设计预览用；正式运行时由 `main()` 注入 SQLite 仓储，
  /// 专注记录也全部来自真实结算。
  factory AppState.demo({DateTime? now}) {
    final DateTime current = now ?? DateTime.now();
    final DateTime today = DateUtils.dateOnly(current);
    return AppState._(
      today,
      InMemoryTaskRepository(_seedTasks(today)),
      InMemoryNoteRepository(_seedNotes(current)),
      InMemoryPlanRepository(_seedPlans(today)),
      InMemoryTimerGroupRepository(
        _groupsFromIds(
          _seedTasks(today).map((TaskItem task) => task.id).toList(),
        ),
      ),
      InMemoryFocusSessionRepository(_seedSessions(today)),
      InMemoryTagRepository(<Tag>[
        Tag(
          id: 'tag_work',
          name: '工作',
          color: Tag.defaultColors[0],
          createdAt: today,
          sortOrder: 0,
        ),
        Tag(
          id: 'tag_study',
          name: '学习',
          color: Tag.defaultColors[1],
          createdAt: today,
          sortOrder: 1,
        ),
        Tag(
          id: 'tag_read',
          name: '阅读',
          color: Tag.defaultColors[2],
          createdAt: today,
          sortOrder: 2,
        ),
      ]),
      InMemoryTimerTemplateRepository(),
      InMemoryPlanSeriesRepository(),
    );
  }

  /// 使用指定仓储构造（供本地持久化、或测试替换实现）
  factory AppState.withRepositories({
    required TaskRepository taskRepository,
    required NoteRepository noteRepository,
    PlanRepository? planRepository,
    TimerGroupRepository? timerGroupRepository,
    FocusSessionRepository? sessionRepository,
    TagRepository? tagRepository,
    TimerTemplateRepository? templateRepository,
    PlanSeriesRepository? seriesRepository,
    List<FocusSession> sessions = const <FocusSession>[],
    DateTime? now,
  }) {
    final DateTime current = now ?? DateTime.now();
    return AppState._(
      DateUtils.dateOnly(current),
      taskRepository,
      noteRepository,
      planRepository ?? InMemoryPlanRepository(),
      timerGroupRepository ?? InMemoryTimerGroupRepository(),
      sessionRepository ?? InMemoryFocusSessionRepository(sessions),
      tagRepository ?? InMemoryTagRepository(),
      templateRepository ?? InMemoryTimerTemplateRepository(),
      seriesRepository ?? InMemoryPlanSeriesRepository(),
    );
  }

  /// 首次安装写入本地存储的演示待办（只调用一次）
  static List<TaskItem> initialTasks(DateTime today) => _seedTasks(today);

  /// 首次安装写入本地存储的演示收集内容（只调用一次）
  static List<InboxNote> initialNotes(DateTime now) => _seedNotes(now);

  /// 首次安装写入本地存储的演示计划（只调用一次）
  static List<PlanEntry> initialPlans(DateTime today) => _seedPlans(today);

  /// 首次安装写入本地存储的演示计时集（只调用一次）
  ///
  /// 成员从「当前实际存在的计时项」里取，而不是写死 id：
  /// 老版本升级上来时本地数据里的 id 和演示数据不一定一样，
  /// 写死会得到两个永远空的计时集。
  static List<TimerGroup> initialGroups(TaskRepository repository) =>
      _groupsFromIds(
        repository.readAll().map((TaskItem task) => task.id).toList(),
      );

  /// 「今天」的日期（只保留年月日），全局共享，避免各页面拿到不同日期。
  final DateTime today;

  final TaskRepository _taskRepository;
  final NoteRepository _noteRepository;
  final PlanRepository _planRepository;
  final TimerGroupRepository _groupRepository;
  final FocusSessionRepository _sessionRepository;
  final TagRepository _tagRepository;
  final TimerTemplateRepository _templateRepository;
  final PlanSeriesRepository _seriesRepository;

  /// 重复计划实例的生成 / 维护
  late final RecurrenceService _recurrence;

  RecurrenceService get recurrence => _recurrence;

  /// 统计结果缓存：数据没变时不重复聚合
  FocusStats? _statsCache;

  /// 数据管理（导出 / 导入 / 清除）服务。
  ///
  /// 为空表示当前跑在旧存储回落的只读模式下（迁移失败时），
  /// 设置页会把三个操作置灰并说明原因，而不是给一个点了会报错的按钮。
  BackupService? _backupService;
  SyncStore? _syncStore;

  /// 挂上多设备同步仓库（仅在 SQLite 模式可用）。
  void attachSyncStore(SyncStore store) {
    _syncStore = store;
  }

  bool get canSync => _syncStore != null;

  Future<SyncSnapshot> buildSyncSnapshot({
    required String deviceId,
    required String deviceName,
    Map<String, Object?> preferences = const <String, Object?>{},
  }) async {
    final SyncStore? store = _syncStore;
    if (store == null) throw StateError('同步不可用');
    return store.createSnapshot(
      deviceId: deviceId,
      deviceName: deviceName,
      preferences: preferences,
    );
  }

  Future<SyncSummary> mergeSyncSnapshot(SyncSnapshot snapshot) async {
    final SyncStore? store = _syncStore;
    if (store == null) throw StateError('同步不可用');
    final SyncSummary summary = await store.merge(snapshot);
    await store.reloadAll();
    refreshAfterDataChange();
    return summary;
  }

  Future<List<Map<String, Object?>>> syncConflicts() async {
    return _syncStore?.openConflicts() ?? const <Map<String, Object?>>[];
  }

  Future<void> resolveSyncConflict(String id, {required bool useRemote}) async {
    await _syncStore?.resolveConflict(id, useRemote: useRemote);
    refreshAfterDataChange();
  }

  /// 挂上数据管理服务（`main()` 装配完 SQLite 仓储后调用）
  void attachBackupService(BackupService service) {
    _backupService = service;
  }

  /// 当前是否支持数据管理
  bool get canManageData => _backupService != null;

  // ---------------------------------------------------------------------------
  // 专注数据
  // ---------------------------------------------------------------------------

  /// 今日专注目标的默认值（分钟）
  static const int defaultFocusGoalMinutes = 120;

  /// 目标下限：30 分钟
  static const int minFocusGoalMinutes = 30;

  /// 目标上限：10 小时
  static const int maxFocusGoalMinutes = 600;

  /// 今日目标在本地偏好里的 key
  static const String focusGoalPrefsKey = 'focus_flow.focus_goal_minutes';

  /// 首次引导是否已经完成 / 关闭
  static const String guideDonePrefsKey = 'focus_flow.guide_done';

  /// 示例计时项的 id 前缀（Seeder 写入，界面上标注为「示例」）
  static const String sampleTaskPrefix = SampleContent.taskPrefix;

  /// 示例计时集的 id 前缀
  static const String sampleGroupPrefix = SampleContent.groupPrefix;

  /// 这条计时项是不是首次安装写入的示例内容
  static bool isSampleTaskId(String id) => SampleContent.isTaskId(id);

  /// 这个计时集是不是首次安装写入的示例内容
  static bool isSampleGroupId(String id) => SampleContent.isGroupId(id);

  bool _guideDone = false;

  /// 引导是否已经结束（创建过真实计时项或手动关闭）
  bool get guideDone => _guideDone;

  /// 是否应该展示首次引导
  bool get shouldShowGuide => !_guideDone;

  /// 用户是否创建过**自己的**计时项（示例内容不算）
  bool get hasUserTasks => _taskRepository.readAll().any(
    (TaskItem task) => !isSampleTaskId(task.id),
  );

  /// 启动时读取引导状态。
  ///
  /// 没有记录时按「库里是否已有用户自己的计时项」推断：
  /// - 全新安装只有示例内容 → 显示引导；
  /// - 从 V0.5.0 升级上来、本来就有数据 → 视为已完成，不打扰老用户。
  Future<void> loadGuideState({
    Iterable<String> knownTaskIds = const <String>[],
  }) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final bool? saved = prefs.getBool(guideDonePrefsKey);
      if (saved != null) {
        _guideDone = saved;
      } else {
        final bool hasOwnTasks = knownTaskIds.isNotEmpty
            ? knownTaskIds.any((String id) => !isSampleTaskId(id))
            : hasUserTasks;
        _guideDone = hasOwnTasks;
        if (hasOwnTasks) {
          await prefs.setBool(guideDonePrefsKey, true);
        }
      }
      notifyListeners();
    } catch (_) {
      // 存储不可用时按「不显示」处理，避免每次启动都弹一次
      _guideDone = true;
    }
  }

  /// 关闭 / 完成引导
  void dismissGuide() {
    if (_guideDone) {
      return;
    }
    _guideDone = true;
    notifyListeners();
    _persistGuideDone();
  }

  /// 从设置页重新查看引导
  void reopenGuide() {
    if (!_guideDone) {
      return;
    }
    _guideDone = false;
    notifyListeners();
    _persistGuideDone(_guideDone);
  }

  void _persistGuideDone([bool value = true]) {
    _guideSaveChain = _guideSaveChain.then((_) async {
      try {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        await prefs.setBool(guideDonePrefsKey, value);
      } catch (_) {
        // 写失败最坏是下次启动再看一次引导，不影响数据
      }
    });
  }

  Future<void> _guideSaveChain = Future<void>.value();

  /// 等引导状态写完（测试与退出前使用）。
  ///
  /// 落盘是串行异步的：界面不需要等，但重启后是否还记得这个选择
  /// 取决于它有没有写完，所以留一个可以 await 的出口。
  Future<void> flushGuideState() => _guideSaveChain;

  int _focusGoalMinutes = defaultFocusGoalMinutes;

  /// 今日专注目标（分钟），用户可以自己改
  int get focusGoalMinutes => _focusGoalMinutes;

  /// 启动时读取用户设置的目标；读不到就用默认值
  Future<void> loadFocusGoal() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final int? saved = prefs.getInt(focusGoalPrefsKey);
      if (saved != null &&
          saved >= minFocusGoalMinutes &&
          saved <= maxFocusGoalMinutes) {
        _focusGoalMinutes = saved;
        notifyListeners();
      }
    } catch (_) {
      // 存储不可用时保持默认目标，不影响启动
    }
  }

  /// 修改今日专注目标，越界值夹回合法区间
  void setFocusGoalMinutes(int minutes) {
    final int value = minutes.clamp(minFocusGoalMinutes, maxFocusGoalMinutes);
    if (value == _focusGoalMinutes) {
      return;
    }
    _focusGoalMinutes = value;
    notifyListeners();
    // 串行落盘：连续拖动滑块会连续触发写入，并发写有可能让旧值最后落地
    _goalSaveChain = _goalSaveChain.then((_) => _persistFocusGoal(value));
  }

  /// 目标写入的串行链（与计时器落盘同一个思路）
  Future<void> _goalSaveChain = Future<void>.value();

  Future<void> _persistFocusGoal(int minutes) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setInt(focusGoalPrefsKey, minutes);
    } catch (_) {
      // 写失败最坏是下次启动回到旧目标
    }
  }

  // ---------------------------------------------------------------------------
  // 计划提醒设置
  // ---------------------------------------------------------------------------

  /// 计划提醒总开关在本地偏好里的 key
  static const String planRemindersPrefsKey =
      'focus_flow.plan_reminders_enabled';

  /// 新建计划时默认提前多少分钟提醒
  static const String reminderLeadPrefsKey = 'focus_flow.reminder_lead_minutes';

  /// 提前提醒的可选项（分钟）。自定义走输入框，不受这个列表限制。
  static const List<int> reminderLeadOptions = <int>[0, 5, 10, 15, 30, 60];

  bool _planRemindersEnabled = true;
  int _reminderLeadMinutes = 10;

  /// 计划提醒总开关。关掉之后所有计划提醒都会被撤销。
  bool get planRemindersEnabled => _planRemindersEnabled;

  /// 新建计划时默认的提前提醒分钟数
  int get reminderLeadMinutes => _reminderLeadMinutes;

  PlanReminderScheduler? _reminderScheduler;
  bool _reminderRefreshQueued = false;

  /// 挂上提醒排程器（只有真机运行才需要；测试里为空）
  void attachReminderScheduler(PlanReminderScheduler scheduler) {
    _reminderScheduler = scheduler;
    refreshPlanReminders(immediate: true);
  }

  Future<void> loadReminderSettings() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final bool? enabled = prefs.getBool(planRemindersPrefsKey);
      if (enabled != null) {
        _planRemindersEnabled = enabled;
      }
      final int? lead = prefs.getInt(reminderLeadPrefsKey);
      if (lead != null && lead >= 0 && lead <= PlanEntry.maxRemindMinutes) {
        _reminderLeadMinutes = lead;
      }
      notifyListeners();
    } catch (_) {
      // 读不到就用默认值
    }
  }

  void setPlanRemindersEnabled(bool enabled) {
    if (_planRemindersEnabled == enabled) {
      return;
    }
    _planRemindersEnabled = enabled;
    notifyListeners();
    _persistReminderSettings();
    refreshPlanReminders(immediate: true);
  }

  void setReminderLeadMinutes(int minutes) {
    final int value = minutes < 0
        ? 0
        : (minutes > PlanEntry.maxRemindMinutes
              ? PlanEntry.maxRemindMinutes
              : minutes);
    if (value == _reminderLeadMinutes) {
      return;
    }
    _reminderLeadMinutes = value;
    notifyListeners();
    _persistReminderSettings();
  }

  void _persistReminderSettings() {
    _reminderSettingsChain = _reminderSettingsChain.then((_) async {
      try {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        await prefs.setBool(planRemindersPrefsKey, _planRemindersEnabled);
        await prefs.setInt(reminderLeadPrefsKey, _reminderLeadMinutes);
      } catch (_) {
        // 忽略
      }
    });
  }

  Future<void> _reminderSettingsChain = Future<void>.value();

  /// 重排全部计划提醒。
  ///
  /// 合并 400ms 内的连续变更：一次编辑可能连触几次「计划变了」，
  /// 每变一次就全量重排一遍系统闹钟太浪费，也没必要。
  void refreshPlanReminders({bool immediate = false}) {
    final PlanReminderScheduler? scheduler = _reminderScheduler;
    if (scheduler == null) {
      return;
    }
    if (immediate) {
      scheduler.reschedule(
        _planRepository.readAll(),
        enabled: _planRemindersEnabled,
      );
      return;
    }
    if (_reminderRefreshQueued) {
      return;
    }
    _reminderRefreshQueued = true;
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      _reminderRefreshQueued = false;
      scheduler.reschedule(
        _planRepository.readAll(),
        enabled: _planRemindersEnabled,
      );
    });
  }

  /// 统计取数入口：页面只跟这个对象打交道
  FocusStats get stats => _statsCache ??= FocusStats(
    sessions: _sessionRepository.readAll(),
    today: today,
  );

  /// 今日已专注分钟数
  int get todayFocusMinutes => (stats.todaySeconds / 60).round();

  /// 连续专注天数（今天没记录时从昨天往前数）
  int get streakDays => stats.streakDays;

  /// 今日专注进度（0~1）
  double get todayFocusProgress {
    final int goal = focusGoalMinutes;
    if (goal <= 0) {
      return 0;
    }
    return (todayFocusMinutes / goal).clamp(0.0, 1.0);
  }

  // ---------------------------------------------------------------------------
  // 计时项（只服务于计时页，不参与计划、四象限与统计）
  // ---------------------------------------------------------------------------

  /// 全部计时项，最近加入的排在最前面。
  ///
  /// 这里放的是「可以反复用的科目」：高数 45 分钟、英语 45 分钟……
  /// 没有完成状态，也不绑定日期，点一次就开始，想再来一遍就再点一次。
  ///
  /// 排序用「仓储里的插入顺序」倒序：新建的永远出现在最上面，
  /// 老版本数据（`scheduledAt` 可能是未来日期）迁移过来也不会乱序。
  List<TaskItem> get tasks {
    final List<TaskItem> result = List<TaskItem>.of(
      _taskRepository.readAll().reversed,
    );
    return List<TaskItem>.unmodifiable(result);
  }

  /// 列表第一项，用于首页计时卡片的「接下来」提示
  TaskItem? get nextTask => tasks.isEmpty ? null : tasks.first;

  /// 切换计时项的完成标记。
  ///
  /// 计时页不使用这个状态（计时项是反复用的），保留能力是为了兼容旧数据与测试。
  bool? toggleTask(String id) {
    final TaskItem? task = _taskRepository.findById(id);
    if (task == null) {
      return null;
    }
    final bool nowDone = !task.isDone;
    _taskRepository.update(task.copyWith(isDone: nowDone));
    notifyListeners();
    return nowDone;
  }

  /// 新增一条计时项，返回新 id（标题为空时返回 null）。
  ///
  /// [timerConfig] 不传就是正计时，保持与 V0.3.1 一致的默认行为。
  /// 返回 id 是为了让「从收集箱整理过来」这类操作可以整体撤销。
  String? addTask({
    required String title,
    Quadrant quadrant = Quadrant.importantNotUrgent,
    String tag = '',
    TaskTimerConfig timerConfig = const TaskTimerConfig(),
  }) {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final String id = randomId('task');
    _taskRepository.insert(
      TaskItem(
        id: id,
        title: trimmed,
        createdAt: DateTime.now(),
        quadrant: quadrant,
        tag: tag,
        timerConfig: timerConfig,
      ),
    );
    // 创建了第一条自己的计时项：引导的使命完成，不再出现
    if (!_guideDone && !isSampleTaskId(id)) {
      _guideDone = true;
      _persistGuideDone();
    }
    notifyListeners();
    return id;
  }

  /// 完整更新一条待办（编辑界面使用）。
  ///
  /// 只覆盖传入的字段，id、完成状态、创建时间都不动，
  /// 因此正在跑的任务不会因为「改了标题」而丢失关联。
  bool updateTask(
    String id, {
    String? title,
    Quadrant? quadrant,
    String? tag,
    TaskTimerConfig? timerConfig,
  }) {
    final TaskItem? task = _taskRepository.findById(id);
    if (task == null) {
      return false;
    }
    final String? trimmed = title?.trim();
    if (trimmed != null && trimmed.isEmpty) {
      return false;
    }
    _taskRepository.update(
      task.copyWith(
        title: trimmed,
        quadrant: quadrant,
        tag: tag,
        timerConfig: timerConfig,
      ),
    );
    notifyListeners();
    return true;
  }

  /// 按 id 查一条待办，不存在返回 null
  TaskItem? taskById(String id) => _taskRepository.findById(id);

  /// 修改待办标题。
  ///
  /// 只改标题，不动 id、不动完成状态、不动所属象限，
  /// 因此正在关联这条任务的计时不会受到影响。
  bool updateTaskTitle(String id, String title) {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    final TaskItem? task = _taskRepository.findById(id);
    if (task == null) {
      return false;
    }
    _taskRepository.update(task.copyWith(title: trimmed));
    notifyListeners();
    return true;
  }

  /// 删除一条待办
  bool deleteTask(String id) {
    if (!_taskRepository.delete(id)) {
      return false;
    }
    // 计时集里引用它的位置一起摘掉，避免留下永远跑不到的悬空项
    _pruneTaskFromGroups(id);
    notifyListeners();
    return true;
  }

  /// 批量删除计时项（长按多选删除），返回实际删掉的条数。
  ///
  /// 只通知一次：否则删 8 项会让整页重建 8 次；计时集成员的清理也只做一轮。
  int deleteTasks(Iterable<String> ids) {
    final List<String> removed = <String>[];
    for (final String id in ids) {
      if (_taskRepository.delete(id)) {
        removed.add(id);
      }
    }
    if (removed.isEmpty) {
      return 0;
    }
    for (final String id in removed) {
      _pruneTaskFromGroups(id);
    }
    notifyListeners();
    return removed.length;
  }

  /// 复制一条待办：内容与计时配置照搬，完成状态重置为未完成
  ///
  /// 用于「同一件事再来一遍」的场景，省得重新配一遍计时参数。
  TaskItem? duplicateTask(String id) {
    final TaskItem? task = _taskRepository.findById(id);
    if (task == null) {
      return null;
    }
    final TaskItem duplicated = TaskItem(
      id: randomId('task'),
      title: task.title,
      createdAt: DateTime.now(),
      quadrant: task.quadrant,
      tag: task.tag,
      timerConfig: task.timerConfig,
    );
    _taskRepository.insert(duplicated);
    notifyListeners();
    return duplicated;
  }

  // ---------------------------------------------------------------------------
  // 计时集（把多个计时项按顺序串起来连续执行）
  // ---------------------------------------------------------------------------

  /// 全部计时集：最近创建的排在最上面
  List<TimerGroup> get timerGroups =>
      List<TimerGroup>.of(_groupRepository.readAll().reversed);

  TimerGroup? timerGroupById(String id) => _groupRepository.findById(id);

  /// 计时集里的计时项，按组内顺序返回。
  ///
  /// 已经被删除的计时项自动跳过：宁可少跑一项，也不要因为悬空 id 卡住整组。
  List<TaskItem> tasksInGroup(TimerGroup group) {
    final List<TaskItem> result = <TaskItem>[];
    for (final String id in group.taskIds) {
      final TaskItem? task = _taskRepository.findById(id);
      if (task != null) {
        result.add(task);
      }
    }
    return List<TaskItem>.unmodifiable(result);
  }

  /// 新建计时集；标题为空时拒绝
  bool addTimerGroup({
    required String title,
    List<String> taskIds = const <String>[],
  }) {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    _groupRepository.insert(
      TimerGroup(
        id: randomId('group'),
        title: trimmed,
        taskIds: _cleanTaskIds(taskIds),
        createdAt: DateTime.now(),
      ),
    );
    notifyListeners();
    return true;
  }

  /// 修改计时集：只覆盖传入的字段
  bool updateTimerGroup(String id, {String? title, List<String>? taskIds}) {
    final TimerGroup? group = _groupRepository.findById(id);
    if (group == null) {
      return false;
    }
    final String? trimmed = title?.trim();
    if (trimmed != null && trimmed.isEmpty) {
      return false;
    }
    _groupRepository.update(
      group.copyWith(
        title: trimmed,
        taskIds: taskIds == null ? null : _cleanTaskIds(taskIds),
      ),
    );
    notifyListeners();
    return true;
  }

  bool deleteTimerGroup(String id) {
    if (!_groupRepository.delete(id)) {
      return false;
    }
    notifyListeners();
    return true;
  }

  /// 批量删除计时集（长按多选删除），返回实际删掉的组数
  int deleteTimerGroups(Iterable<String> ids) {
    int count = 0;
    for (final String id in ids) {
      if (_groupRepository.delete(id)) {
        count++;
      }
    }
    if (count > 0) {
      notifyListeners();
    }
    return count;
  }

  /// 组内只丢掉空 id，**不去重**：同一项可以在一组里出现多次
  static List<String> _cleanTaskIds(List<String> ids) {
    final List<String> result = <String>[];
    for (final String id in ids) {
      if (id.isNotEmpty) {
        result.add(id);
      }
    }
    return result;
  }

  /// 计时项被删除后，把引用它的计时集里的这一项也摘掉
  void _pruneTaskFromGroups(String taskId) {
    for (final TimerGroup group in _groupRepository.readAll()) {
      if (!group.taskIds.contains(taskId)) {
        continue;
      }
      _groupRepository.update(
        group.copyWith(
          taskIds: group.taskIds
              .where((String id) => id != taskId)
              .toList(growable: false),
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // 计划数据（「哪天几点做什么」，四象限与首页都读这份）
  // ---------------------------------------------------------------------------

  /// 按 id 取一条计划（不存在返回 null）
  PlanEntry? planById(String id) => _planRepository.findById(id);

  /// 某个重复系列的全部实例（含归档与已完成的）
  List<PlanEntry> plansBySeries(String seriesId) =>
      List<PlanEntry>.unmodifiable(_planRepository.bySeries(seriesId));

  /// 指定日期的计划，按时间升序。
  ///
  /// 只算「已安排、未归档」的：未安排任务没有日期，归档任务不回到日历。
  List<PlanEntry> plansOn(DateTime day) {    final List<PlanEntry> result =
        _planRepository
            .readAll()
            .where(
              (PlanEntry plan) =>
                  plan.scheduled &&
                  !plan.archived &&
                  DateUtils.isSameDay(plan.at, day),
            )
            .toList()
          ..sort(_byPlanTime);
    return List<PlanEntry>.unmodifiable(result);
  }

  /// 一段时间内的计划（含两端），日历月 / 周视图按这个取数。
  ///
  /// 先按日期窗口筛，再按时间排序：不依赖仓储的顺序，也不做任何分页，
  /// 日历一个月最多几百条，一次性取完比多次查询更简单可靠。
  List<PlanEntry> plansBetween(DateTime from, DateTime to) {
    final DateTime start = DateUtils.dateOnly(from);
    final DateTime end = DateUtils.dateOnly(to).add(const Duration(days: 1));
    final List<PlanEntry> result =
        _planRepository
            .readAll()
            .where(
              (PlanEntry plan) =>
                  plan.scheduled &&
                  !plan.archived &&
                  !plan.at.isBefore(start) &&
                  plan.at.isBefore(end),
            )
            .toList()
          ..sort(_byPlanTime);
    return List<PlanEntry>.unmodifiable(result);
  }

  /// 未安排任务：有内容但没有落到具体日期
  List<PlanEntry> get unscheduledPlans {
    final List<PlanEntry> result =
        _planRepository
            .readAll()
            .where((PlanEntry plan) => !plan.scheduled && !plan.archived)
            .toList()
          ..sort(
            (PlanEntry a, PlanEntry b) => b.createdAt.compareTo(a.createdAt),
          );
    return List<PlanEntry>.unmodifiable(result);
  }

  /// 已归档的计划
  List<PlanEntry> get archivedPlans {
    final List<PlanEntry> result =
        _planRepository
            .readAll()
            .where((PlanEntry plan) => plan.archived)
            .toList()
          ..sort((PlanEntry a, PlanEntry b) => b.at.compareTo(a.at));
    return List<PlanEntry>.unmodifiable(result);
  }

  static int _byPlanTime(PlanEntry a, PlanEntry b) {
    final int byTime = a.at.compareTo(b.at);
    if (byTime != 0) {
      return byTime;
    }
    // 同一时刻按全天优先，再按创建时间，保证顺序稳定
    if (a.allDay != b.allDay) {
      return a.allDay ? -1 : 1;
    }
    return a.createdAt.compareTo(b.createdAt);
  }

  /// 今天的计划
  List<PlanEntry> get todayPlans => plansOn(today);

  int get todayPlanCount => todayPlans.length;

  int get doneTodayPlanCount =>
      todayPlans.where((PlanEntry plan) => plan.isDone).length;

  /// 今天已完成的比例（0~1），首页与完成卡片都读这个
  double get todayPlanProgress {
    final int total = todayPlanCount;
    if (total == 0) {
      return 0;
    }
    return doneTodayPlanCount / total;
  }

  /// 某个象限在指定范围内要处理的事（未完成在前，已完成在后）
  ///
  /// V1.1.1 只对重复计划做了日期过滤，普通计划仍是「全部日期」，
  /// 于是上周做完的事会一直挂在今天的格子里。V1.1.2 起统一按 [range]
  /// 过滤：日 / 周 / 月三种范围共用同一套口径，已完成沉到格子末尾。
  ///
  /// 过滤放在数据组装层而不是渲染层，页面拿到的就是该显示的集合，
  /// 计数与列表自然一致。
  List<PlanEntry> plansInQuadrant(
    Quadrant quadrant, {
    QuadrantRange range = QuadrantRange.day,
  }) => QuadrantPlans.forQuadrant(
    _planRepository.readAll(),
    quadrant: quadrant,
    today: today,
    range: range,
  );

  /// 指定日期是否有计划（日期条上用来打点）
  bool hasPlansOn(DateTime day) => _planRepository.readAll().any(
    (PlanEntry plan) =>
        plan.scheduled && !plan.archived && DateUtils.isSameDay(plan.at, day),
  );

  /// 参与统计的计划数（已安排、未归档）
  int get planCount => _planRepository
      .readAll()
      .where((PlanEntry p) => p.scheduled && !p.archived)
      .length;

  int get donePlanCount => _planRepository
      .readAll()
      .where((PlanEntry p) => p.scheduled && !p.archived && p.isDone)
      .length;

  /// 已完成的计划占全部计划的比例（0~1）
  double get planProgress {
    final int total = planCount;
    if (total == 0) {
      return 0;
    }
    return donePlanCount / total;
  }

  /// 切换计划完成状态，返回切换后的状态；找不到时返回 null
  bool? togglePlan(String id) {
    final PlanEntry? plan = _planRepository.findById(id);
    if (plan == null) {
      return null;
    }
    final bool nowDone = !plan.isDone;
    _planRepository.update(
      plan.copyWith(
        isDone: nowDone,
        // 勾掉一条计划算「真正用到」：按最近使用排序时它会浮上来
        lastUsedAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    notifyListeners();
    return nowDone;
  }

  /// 新增一条计划
  bool addPlan({
    required String title,
    required DateTime at,
    String note = '',
    Quadrant? quadrant,
  }) {
    return createPlan(title: title, at: at, note: note, quadrant: quadrant) !=
        null;
  }

  /// 新增一条计划并返回它（收集箱转计划后需要拿到 id 做撤销）
  ///
  /// [quadrant] 为空表示「不加入四象限」——这是 V1.1.1 起的默认值：
  /// 用户没主动选象限，计划就只待在计划列表里，不替他归类。
  PlanEntry? createPlan({
    required String title,
    required DateTime at,
    String note = '',
    Quadrant? quadrant,
    DateTime? endAt,
    bool allDay = false,
    bool scheduled = true,
    int remindBeforeMinutes = PlanEntry.remindOff,
    bool remindDue = false,
    List<String> tagIds = const <String>[],
  }) {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final DateTime now = DateTime.now();
    final PlanEntry plan = PlanEntry(
      id: randomId('plan'),
      title: trimmed,
      at: at,
      endAt: endAt != null && endAt.isAfter(at) ? endAt : null,
      allDay: allDay,
      scheduled: scheduled,
      note: note.trim(),
      quadrant: quadrant,
      createdAt: now,
      remindBeforeMinutes: _clampRemind(remindBeforeMinutes),
      remindDue: remindDue,
      tagIds: _cleanTagIds(tagIds),
      updatedAt: now,
    );
    _planRepository.insert(plan);
    notifyListeners();
    refreshPlanReminders();
    return plan;
  }

  /// 新建一条「未安排」计划：有内容，先不落到日历上
  PlanEntry? createUnscheduledPlan({
    required String title,
    String note = '',
    Quadrant? quadrant,
    int remindBeforeMinutes = PlanEntry.remindOff,
    bool remindDue = false,
  }) {
    final DateTime now = DateTime.now();
    return createPlan(
      title: title,
      at: DateUtils.dateOnly(now),
      note: note,
      quadrant: quadrant,
      scheduled: false,
      remindBeforeMinutes: remindBeforeMinutes,
      remindDue: remindDue,
    );
  }

  static int _clampRemind(int minutes) {
    if (minutes < 0) {
      return PlanEntry.remindOff;
    }
    return minutes > PlanEntry.maxRemindMinutes
        ? PlanEntry.maxRemindMinutes
        : minutes;
  }

  /// 「这个参数没传」的哨兵。
  ///
  /// 只用于可空字段（目前是象限）：`null` 是一个有意义的取值（未归类），
  /// 不能再用 `null` 表示「没传」。
  static const Object _unset = Object();

  /// 去重、去空，保证存进去的标签 id 列表是干净的
  static List<String> _cleanTagIds(List<String> ids) {    final List<String> clean = <String>[];
    for (final String id in ids) {
      if (id.isNotEmpty && !clean.contains(id)) {
        clean.add(id);
      }
    }
    return List<String>.unmodifiable(clean);
  }

  /// 给一条计划设置标签（替换式）
  bool setPlanTags(String id, List<String> tagIds) =>
      updatePlan(id, tagIds: tagIds);

  /// 修改一条计划：只覆盖传入的字段，id 与创建时间不变。
  ///
  /// 重复计划的某一期被单独修改时，自动打上 exception 标记：
  /// 之后「修改整个系列」会跳过它，不会把用户手改的内容盖掉。
  ///
  /// [quadrant] 用哨兵区分三种意图：不传 = 不动归类；传 `null` = 移出四象限；
  /// 传某个象限 = 归到该象限。区分不出来就会出现「改个标题，归类被悄悄重置」
  /// 这种最难排查的问题。
  bool updatePlan(
    String id, {
    String? title,
    DateTime? at,
    String? note,
    Object? quadrant = _unset,
    DateTime? endAt,
    bool clearEndAt = false,
    bool? allDay,
    bool? scheduled,
    int? remindBeforeMinutes,
    bool? remindDue,
    List<String>? tagIds,
  }) {
    final PlanEntry? plan = _planRepository.findById(id);
    if (plan == null) {
      return false;
    }
    final String? trimmed = title?.trim();
    if (trimmed != null && trimmed.isEmpty) {
      return false;
    }
    final bool becomesScheduled = scheduled ?? plan.scheduled;
    _planRepository.update(
      plan.copyWith(
        title: trimmed,
        at: at,
        note: note?.trim(),
        quadrant: identical(quadrant, _unset)
            ? plan.quadrant
            : quadrant as Quadrant?,
        endAt: clearEndAt ? null : (endAt ?? plan.endAt),
        allDay: allDay,
        scheduled: becomesScheduled,
        // 单次修改重复计划的某一期：标记为例外
        isException: plan.isRecurring ? true : plan.isException,
        remindBeforeMinutes: remindBeforeMinutes == null
            ? null
            : _clampRemind(remindBeforeMinutes),
        remindDue: remindDue,
        tagIds: tagIds == null ? null : _cleanTagIds(tagIds),
        updatedAt: DateTime.now(),
      ),
    );
    notifyListeners();
    refreshPlanReminders();
    return true;
  }

  /// 删除一条计划。
  ///
  /// 重复计划的某一期走「跳过」：删掉这一行并在系列里留一条 skipped，
  /// 否则下次生成会把它插回来。
  bool deletePlan(String id) {
    final PlanEntry? plan = _planRepository.findById(id);
    if (plan == null) {
      return false;
    }
    if (plan.isRecurring) {
      _recurrence.skipOccurrence(plan);
    } else if (!_planRepository.delete(id)) {
      return false;
    }
    notifyListeners();
    refreshPlanReminders();
    return true;
  }

  /// 归档 / 取消归档一条计划。
  ///
  /// [wholeSeries] 为 true 且这条计划属于重复系列时，归档整个系列：
  /// 停止生成未来周期，已经存在的历史实例与完成记录原样保留。
  bool setPlanArchived(String id, bool archived, {bool wholeSeries = false}) {
    final PlanEntry? plan = _planRepository.findById(id);
    if (plan == null) {
      return false;
    }
    if (wholeSeries && plan.seriesId != null) {
      for (final PlanEntry item in _planRepository.bySeries(plan.seriesId!)) {
        _planRepository.update(
          item.copyWith(archived: archived, updatedAt: DateTime.now()),
        );
      }
      final PlanSeries? series = _seriesRepository.findById(plan.seriesId!);
      if (series != null && series.archived != archived) {
        _seriesRepository.update(
          series.copyWith(archived: archived, updatedAt: DateTime.now()),
        );
      }
      notifyListeners();
      refreshPlanReminders();
      return true;
    }
    _planRepository.update(
      plan.copyWith(archived: archived, updatedAt: DateTime.now()),
    );
    notifyListeners();
    refreshPlanReminders();
    return true;
  }

  /// 记一次「真正用到这条计划」：按最近使用排序靠它
  void touchPlan(String id, {DateTime? at}) {
    final PlanEntry? plan = _planRepository.findById(id);
    if (plan == null) {
      return;
    }
    _planRepository.update(plan.copyWith(lastUsedAt: at ?? DateTime.now()));
    notifyListeners();
  }

  /// 把一条未安排计划安排到某个日期
  bool schedulePlan(
    String id,
    DateTime at, {
    DateTime? endAt,
    bool allDay = false,
  }) {
    return updatePlan(
      id,
      at: at,
      endAt: endAt,
      allDay: allDay,
      scheduled: true,
    );
  }

  /// 移动计划到另一天，保留原来的时分与时长（拖动改日期用）
  bool movePlanToDay(String id, DateTime day) {
    final PlanEntry? plan = _planRepository.findById(id);
    if (plan == null) {
      return false;
    }
    final DateTime target = DateTime(
      day.year,
      day.month,
      day.day,
      plan.at.hour,
      plan.at.minute,
    );
    if (plan.isRecurring) {
      _recurrence.moveOccurrence(plan, newStart: target);
      notifyListeners();
      refreshPlanReminders();
      return true;
    }
    return updatePlan(id, at: target);
  }

  // ---------------------------------------------------------------------------
  // 重复计划
  // ---------------------------------------------------------------------------

  /// 全部重复系列
  List<PlanSeries> get planSeries =>
      List<PlanSeries>.unmodifiable(_seriesRepository.readAll());

  PlanSeries? seriesById(String id) => _seriesRepository.findById(id);

  /// 新建重复计划：写系列 + 立刻生成首期
  PlanSeries? createRecurringPlan({
    required String title,
    required DateTime startAt,
    required RecurrenceRule rule,
    DateTime? endAt,
    String note = '',
    Quadrant? quadrant,
    bool allDay = false,
    int remindBeforeMinutes = PlanEntry.remindOff,
    bool remindDue = false,
    List<String> tagIds = const <String>[],
  }) {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final PlanSeries series = _recurrence.createSeries(
      id: randomId('series'),
      title: trimmed,
      startAt: startAt,
      rule: rule,
      endAt: endAt != null && endAt.isAfter(startAt) ? endAt : null,
      note: note.trim(),
      quadrant: quadrant,
      allDay: allDay,
      remindBeforeMinutes: _clampRemind(remindBeforeMinutes),
      remindDue: remindDue,
      tagIds: _cleanTagIds(tagIds),
    );
    notifyListeners();
    refreshPlanReminders();
    return series;
  }

  /// 修改整个系列（规则 + 未来实例）
  bool updateRecurringSeries(PlanSeries updated) {
    if (updated.title.trim().isEmpty) {
      return false;
    }
    _recurrence.applySeriesEdit(
      updated.copyWith(title: updated.title.trim(), note: updated.note.trim()),
    );
    notifyListeners();
    refreshPlanReminders();
    return true;
  }

  /// 把某一期的改动推广到整个系列：日期整体平移，时刻与时长取这次的值。
  ///
  /// 规则必须跟着平移，否则「挪到周三」对按星期重复的系列毫无作用：
  /// - 每天：只平移锚点；
  /// - 每周：把选中的星期整体平移相同的天数；
  /// - 每月：每月日期改成新的日号（短月由规则夹到最后一天）。
  ///
  /// 已完成的历史期、以及被单独改过的那几期仍然由 [RecurrenceService]
  /// 保护，不会被这次平移覆盖。
  bool shiftSeriesFromOccurrence(
    PlanEntry plan,
    DateTime newStart, {
    DateTime? newEnd,
  }) {
    final String? seriesId = plan.seriesId;
    if (seriesId == null) {
      return false;
    }
    final PlanSeries? series = _seriesRepository.findById(seriesId);
    if (series == null) {
      return false;
    }

    final DateTime oldDay = DateUtils.dateOnly(plan.at);
    final DateTime newDay = DateUtils.dateOnly(newStart);
    final int dayDelta = newDay.difference(oldDay).inDays;

    RecurrenceRule rule = series.rule;
    switch (rule.freq) {
      case RecurrenceFreq.daily:
        break;
      case RecurrenceFreq.weekly:
        final Set<int> base = rule.weekdays.isEmpty
            ? <int>{oldDay.weekday}
            : rule.weekdays;
        rule = rule.copyWith(
          weekdays: <int>{
            for (final int weekday in base) _wrapWeekday(weekday + dayDelta),
          },
        );
      case RecurrenceFreq.monthly:
        rule = rule.copyWith(monthDay: newDay.day);
    }

    final DateTime anchor = DateUtils.dateOnly(series.startAt)
        .add(Duration(days: dayDelta));
    final DateTime startAt = series.allDay
        ? anchor
        : DateTime(
            anchor.year,
            anchor.month,
            anchor.day,
            newStart.hour,
            newStart.minute,
          );
    final Duration? span = newEnd == null
        ? series.duration
        : newEnd.difference(newStart);
    final DateTime? endAt = span == null || span <= Duration.zero
        ? null
        : startAt.add(span);

    return updateRecurringSeries(
      series.copyWith(startAt: startAt, endAt: endAt, rule: rule),
    );
  }

  /// 把 1..7 之外的星期数绕回本周（-1 → 7，8 → 1）
  static int _wrapWeekday(int weekday) => ((weekday - 1) % 7 + 7) % 7 + 1;

  /// 归档整个系列：停止生成未来实例，历史保留
  bool archiveSeries(String id) {
    if (_seriesRepository.findById(id) == null) {
      return false;
    }
    _recurrence.archiveSeries(id);
    notifyListeners();
    refreshPlanReminders();
    return true;
  }

  /// 恢复系列：重新开始生成
  bool restoreSeries(String id) {
    final PlanSeries? series = _seriesRepository.findById(id);
    if (series == null) {
      return false;
    }
    _seriesRepository.update(
      series.copyWith(archived: false, updatedAt: DateTime.now()),
    );
    _recurrence.ensureSeries(
      series.copyWith(archived: false),
      DateUtils.dateOnly(DateTime.now()),
      DateUtils.dateOnly(
        DateTime.now().add(
          const Duration(days: RecurrenceService.forwardHorizonDays),
        ),
      ),
    );
    notifyListeners();
    refreshPlanReminders();
    return true;
  }

  /// 彻底删除系列与它的全部实例
  bool deleteSeries(String id) {
    if (_seriesRepository.findById(id) == null) {
      return false;
    }
    _recurrence.purgeSeries(id);
    notifyListeners();
    refreshPlanReminders();
    return true;
  }

  /// 补齐 [from, to] 窗口内的重复计划实例（日历翻页时调用）
  ///
  /// 只补缺失的，已存在的（包括已完成的）一律不动。
  int ensurePlanInstances(DateTime from, DateTime to) {
    final int inserted = _recurrence.ensureRange(from, to);
    if (inserted > 0) {
      notifyListeners();
      refreshPlanReminders();
    }
    return inserted;
  }

  /// 启动时的默认补齐（近 30 天到未来 120 天）
  int ensureDefaultPlanInstances() {
    final int inserted = _recurrence.ensureDefault();
    if (inserted > 0) {
      notifyListeners();
      refreshPlanReminders();
    }
    return inserted;
  }

  // ---------------------------------------------------------------------------
  // 标签
  // ---------------------------------------------------------------------------

  /// 计划那一套标签（日历着色、计划页筛选用）
  List<Tag> get planTags => _tagRepository.readAll(TagScope.plan);

  /// 计时项那一套标签。与计划标签互不相通，同名也不算重复。
  List<Tag> get taskTags => _tagRepository.readAll(TagScope.task);

  /// 按作用域取标签
  List<Tag> tagsOf(TagScope scope) => _tagRepository.readAll(scope);

  Tag? tagById(String id) => _tagRepository.findById(id);

  /// 新建标签。同一套里同名（忽略大小写）时直接返回已有的那个，不重复建；
  /// 计划和计时项各有一套，两边可以各有一个「工作」。
  Tag? addTag(String name, {int? color, TagScope scope = TagScope.plan}) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final Tag? existing = _tagRepository.findByName(trimmed, scope);
    if (existing != null) {
      return existing;
    }
    final List<Tag> all = _tagRepository.readAll(scope);
    final Tag tag = Tag(
      id: randomId('tag'),
      name: trimmed,
      color:
          color ??
          Tag.defaultColors[all.length % Tag.defaultColors.length],
      createdAt: DateTime.now(),
      scope: scope,
      sortOrder: all.isEmpty ? 0 : all.last.sortOrder + 1,
    );
    _tagRepository.insert(tag);
    notifyListeners();
    return tag;
  }

  bool updateTag(String id, {String? name, int? color}) {
    final Tag? tag = _tagRepository.findById(id);
    if (tag == null) {
      return false;
    }
    final String? trimmed = name?.trim();
    if (trimmed != null && trimmed.isEmpty) {
      return false;
    }
    if (trimmed != null) {
      final Tag? clash = _tagRepository.findByName(trimmed, tag.scope);
      if (clash != null && clash.id != id) {
        return false;
      }
    }
    _tagRepository.update(tag.copyWith(name: trimmed, color: color));
    notifyListeners();
    return true;
  }

  /// 删除标签：只摘掉关联，计划与计时项一条都不删
  bool deleteTag(String id) {
    final Tag? tag = _tagRepository.findById(id);
    if (tag == null || !_tagRepository.delete(id)) {
      return false;
    }
    for (final TaskItem task in _taskRepository.readAll()) {
      if (task.tagIds.contains(id)) {
        _taskRepository.update(
          task.copyWith(
            tagIds: task.tagIds.where((String tagId) => tagId != id).toList(),
          ),
        );
      }
    }
    for (final PlanEntry plan in _planRepository.readAll()) {
      if (plan.tagIds.contains(id)) {
        _planRepository.update(
          plan.copyWith(
            tagIds: plan.tagIds.where((String tagId) => tagId != id).toList(),
          ),
        );
      }
    }
    notifyListeners();
    refreshPlanReminders();
    return true;
  }

  /// 按查询条件取计划（普通列表、搜索结果与归档列表共用）
  List<PlanEntry> queryPlans(PlanQuery query) =>
      query.apply(_planRepository.readAll());

  /// 设置某个任务的标签集合
  bool setTaskTags(String taskId, List<String> tagIds) {
    final TaskItem? task = _taskRepository.findById(taskId);
    if (task == null) {
      return false;
    }
    _taskRepository.update(task.copyWith(tagIds: List<String>.of(tagIds)));
    notifyListeners();
    return true;
  }

  // ---------------------------------------------------------------------------
  // 任务的搜索 / 筛选 / 排序 / 归档
  // ---------------------------------------------------------------------------

  /// 按查询条件取任务（普通列表与归档列表共用）
  List<TaskItem> queryTasks(TaskQuery query) =>
      query.apply(_taskRepository.readAll());

  /// 已归档任务
  List<TaskItem> get archivedTasks => _taskRepository
      .readAll()
      .where((TaskItem task) => task.archived)
      .toList(growable: false);

  /// 归档 / 取消归档。不改完成状态、不删计时记录。
  bool setTaskArchived(String id, bool archived) {
    final TaskItem? task = _taskRepository.findById(id);
    if (task == null) {
      return false;
    }
    _taskRepository.update(task.copyWith(archived: archived));
    notifyListeners();
    return true;
  }

  /// 批量归档
  int archiveTasks(Iterable<String> ids) {
    int count = 0;
    for (final String id in ids) {
      final TaskItem? task = _taskRepository.findById(id);
      if (task == null || task.archived) {
        continue;
      }
      _taskRepository.update(task.copyWith(archived: true));
      count++;
    }
    if (count > 0) {
      notifyListeners();
    }
    return count;
  }

  /// 记一次「真正使用」：启动计时、完成一次专注时调用。
  ///
  /// 刻意不在打开列表时调用——否则「最近使用」会退化成「最近打开」。
  void touchTask(String id, {DateTime? at}) {
    final TaskItem? task = _taskRepository.findById(id);
    if (task == null) {
      return;
    }
    _taskRepository.update(task.copyWith(lastUsedAt: at ?? DateTime.now()));
    // 不 notify：排序变化由页面下次刷新自然体现，避免计时开始瞬间整页重建
  }

  // ---------------------------------------------------------------------------
  // 计时模板
  // ---------------------------------------------------------------------------

  List<TimerTemplate> get timerTemplates => _templateRepository.readAll();

  TimerTemplate? templateById(String id) => _templateRepository.findById(id);

  /// 新建个人模板
  TimerTemplate? addTimerTemplate({
    required String name,
    required TaskTimerConfig config,
  }) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final List<TimerTemplate> all = _templateRepository.readAll();
    final TimerTemplate template = TimerTemplate(
      id: randomId('template'),
      name: trimmed,
      config: config.normalized(),
      createdAt: DateTime.now(),
      sortOrder: all.isEmpty ? 0 : all.last.sortOrder + 1,
    );
    _templateRepository.insert(template);
    notifyListeners();
    return template;
  }

  bool updateTimerTemplate(String id, {String? name, TaskTimerConfig? config}) {
    final TimerTemplate? template = _templateRepository.findById(id);
    if (template == null) {
      return false;
    }
    final String? trimmed = name?.trim();
    if (trimmed != null && trimmed.isEmpty) {
      return false;
    }
    _templateRepository.update(
      template.copyWith(name: trimmed, config: config?.normalized()),
    );
    notifyListeners();
    return true;
  }

  /// 删除模板。内置模板不可删（它们是可以被改参数的「能力」）。
  bool deleteTimerTemplate(String id) {
    final bool removed = _templateRepository.delete(id);
    if (removed) {
      notifyListeners();
    }
    return removed;
  }

  // ---------------------------------------------------------------------------
  // 专注记录（真实结算写入，落库由仓储负责）
  // ---------------------------------------------------------------------------

  /// 写入一条已经结算好的专注记录。
  ///
  /// 幂等：同一条记录重复提交只会留一条（id 由会话确定性生成）。
  void recordSession(FocusSession session) {
    _sessionRepository.insert(session);
    _statsCache = null;
    notifyListeners();
  }

  /// 数据被删除或导入后调用。
  ///
  /// 仓储的内存镜像已经由数据服务整体换过，这里只负责丢掉统计缓存并
  /// 通知所有页面重建——首页、计时、计划、四象限、收集箱、统计一起刷新。
  void refreshAfterDataChange() {
    _statsCache = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 数据管理（导出 / 导入 / 清除）
  // ---------------------------------------------------------------------------

  /// 攒一份备份（导出用）。
  ///
  /// [activeTimer] 是计时控制器冻结后的活动计时快照，[preferences] 是外观偏好。
  Future<BackupDocument> buildBackup({
    Map<String, Object?>? activeTimer,
    Map<String, Object?> preferences = const <String, Object?>{},
  }) async {
    final BackupService? service = _backupService;
    if (service == null) {
      throw StateError('数据管理不可用');
    }
    return service.build(activeTimer: activeTimer, preferences: preferences);
  }

  /// 导入备份：整体替换本机数据，然后刷新全部页面与统计。
  ///
  /// 调用前必须已经通过 [BackupCodec.decode] 的校验；抛异常时数据保持原样
  /// （事务已回滚），由界面给出失败提示。
  Future<void> importBackup(BackupDocument document) async {
    final BackupService? service = _backupService;
    if (service == null) {
      throw StateError('数据管理不可用');
    }
    await service.apply(document);
    // 备份里有没有「用户自己的」计时项决定还需不需要引导：
    // 恢复到一份空备份 / 只有示例的备份，就跟刚装好一样把引导放出来。
    _guideDone = hasUserTasks;
    _persistGuideDone(_guideDone);
    refreshAfterDataChange();
  }

  /// 清除全部业务数据（保留外观偏好、表结构与版本）。
  Future<void> deleteAllData() async {
    final BackupService? service = _backupService;
    if (service == null) {
      throw StateError('数据管理不可用');
    }
    await service.clearAll();
    // 清空数据等于回到刚装好的样子：引导卡重新出现，告诉用户从哪开始。
    // 示例内容不会跟着重建（Seeder 标记还留着），所以这里只放引导、不塞数据。
    _guideDone = false;
    _persistGuideDone(false);
    refreshAfterDataChange();
  }

  /// 各业务表的行数（数据管理页自查与测试用）
  Future<Map<String, int>> dataCounts() async {
    final BackupService? service = _backupService;
    if (service == null) {
      return const <String, int>{};
    }
    return service.counts();
  }

  /// 按分钟记录一次专注（兼容旧调用与测试）。
  ///
  /// 正式流程统一走 [recordSession]，这样才能带上模式、目标时长、
  /// 完成状态与任务名快照。
  void recordFocusSession({
    required int minutes,
    String category = '专注',
    DateTime? startedAt,
  }) {
    if (minutes <= 0) {
      return;
    }
    final DateTime start = startedAt ?? DateTime.now();
    final DateTime end = start.add(Duration(minutes: minutes));
    recordSession(
      FocusSession(
        id: randomId('fs_manual'),
        taskTitleSnapshot: category,
        mode: TimerMode.stopwatch,
        startedAt: start,
        endedAt: end,
        actualFocusSeconds: minutes * 60,
        targetSeconds: 0,
        completionReason: FocusEndReason.targetReached,
        createdAt: end,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 收集箱数据
  // ---------------------------------------------------------------------------

  /// 收集箱内容，按创建时间倒序
  List<InboxNote> get notes {
    final List<InboxNote> sorted = List<InboxNote>.of(_noteRepository.readAll())
      ..sort((InboxNote a, InboxNote b) => b.createdAt.compareTo(a.createdAt));
    return List<InboxNote>.unmodifiable(sorted);
  }

  int get noteCount => _noteRepository.readAll().length;

  /// 记录一个新想法
  void addNote(String content) {
    final String trimmed = content.trim();
    if (trimmed.isEmpty) {
      return;
    }
    _noteRepository.insert(
      InboxNote(
        id: randomId('note'),
        content: trimmed,
        createdAt: DateTime.now(),
      ),
    );
    notifyListeners();
  }

  /// 删除一条记录，返回被删除的对象以便「撤销」
  InboxNote? removeNote(String id) {
    final InboxNote? note = _noteRepository.findById(id);
    if (note == null || !_noteRepository.delete(id)) {
      return null;
    }
    notifyListeners();
    return note;
  }

  /// 撤销删除
  void restoreNote(InboxNote note) {
    _noteRepository.insert(note);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 模拟数据
  // ---------------------------------------------------------------------------

  static List<TaskItem> _seedTasks(DateTime today) {
    DateTime at(int hour, int minute) =>
        DateTime(today.year, today.month, today.day, hour, minute);

    // 创建时间按列表顺序递增，保证首次安装后顺序稳定
    int seq = 0;
    DateTime created() => at(8, 0).add(Duration(minutes: seq++ * 7));

    return <TaskItem>[
      TaskItem(
        id: 't01',
        title: '完成产品需求文档 v2',
        createdAt: created(),
        quadrant: Quadrant.urgentImportant,
        tag: '工作',
      ),
      TaskItem(
        id: 't02',
        title: '回复客户邮件',
        createdAt: created(),
        quadrant: Quadrant.urgentNotImportant,
        tag: '沟通',
        isDone: true,
      ),
      TaskItem(
        id: 't03',
        title: '深度阅读《深度工作》第 3 章',
        createdAt: created(),
        quadrant: Quadrant.importantNotUrgent,
        tag: '学习',
        timerConfig: const TaskTimerConfig(
          mode: TimerMode.pomodoro,
          focusMinutes: 25,
          shortBreakMinutes: 5,
          longBreakMinutes: 15,
          longBreakInterval: 4,
          targetFocusRounds: 2,
        ),
      ),
      TaskItem(
        id: 't04',
        title: '整理本周复盘笔记',
        createdAt: created(),
        quadrant: Quadrant.importantNotUrgent,
        tag: '复盘',
        isDone: true,
      ),
      TaskItem(
        id: 't05',
        title: '散步 20 分钟，放松一下',
        createdAt: created(),
        quadrant: Quadrant.notUrgentNotImportant,
        tag: '生活',
        timerConfig: const TaskTimerConfig(
          mode: TimerMode.countdown,
          countdownMinutes: 20,
        ),
      ),
      TaskItem(
        id: 't06',
        title: '梳理季度目标',
        createdAt: created(),
        quadrant: Quadrant.importantNotUrgent,
        tag: '工作',
        isDone: true,
      ),
      TaskItem(
        id: 't07',
        title: '与设计师对齐视觉稿',
        createdAt: created(),
        quadrant: Quadrant.urgentImportant,
        tag: '协作',
      ),
      TaskItem(
        id: 't08',
        title: '准备周会材料',
        createdAt: created(),
        quadrant: Quadrant.importantNotUrgent,
        tag: '工作',
      ),
    ];
  }

  /// 演示计划：今天两条、明天一条
  ///
  /// 这三条**显式**带上象限：它们是给设计预览与界面测试看的示例内容，
  /// 目的就是让四象限一打开就有东西可看。普通用户新建的计划不会这样——
  /// 那是 `null`（未归类），必须由用户自己选。
  static List<PlanEntry> _seedPlans(DateTime today) {
    DateTime at(DateTime day, int hour, int minute) =>
        DateTime(day.year, day.month, day.day, hour, minute);

    final DateTime tomorrow = today.add(const Duration(days: 1));
    final DateTime created = at(today, 8, 0);

    return <PlanEntry>[
      PlanEntry(
        id: 'p01',
        title: '晨会：对齐本周排期',
        at: at(today, 9, 30),
        note: '带上上周的进度表',
        quadrant: Quadrant.urgentImportant,
        createdAt: created,
      ),
      PlanEntry(
        id: 'p02',
        title: '晚上跑步 3 公里',
        at: at(today, 20, 0),
        quadrant: Quadrant.importantNotUrgent,
        createdAt: created.add(const Duration(minutes: 1)),
      ),
      PlanEntry(
        id: 'p03',
        title: '牙科复诊',
        at: at(tomorrow, 15, 0),
        note: '记得带医保卡',
        quadrant: Quadrant.importantNotUrgent,
        createdAt: created.add(const Duration(minutes: 2)),
      ),
    ];
  }

  /// 演示计时集：从实际存在的计时项里按顺序取，避免引用到不存在的 id
  static List<TimerGroup> _groupsFromIds(List<String> ids) {
    if (ids.length < 2) {
      return const <TimerGroup>[];
    }
    final DateTime created = DateTime(2026, 1, 1, 8);
    final List<TimerGroup> groups = <TimerGroup>[
      TimerGroup(
        id: 'g01',
        title: '上午两件事',
        taskIds: ids.sublist(0, 2),
        createdAt: created,
      ),
    ];
    if (ids.length >= 4) {
      groups.add(
        TimerGroup(
          id: 'g02',
          title: '读书加散步',
          taskIds: <String>[ids[2], ids[3]],
          createdAt: created.add(const Duration(minutes: 1)),
        ),
      );
    }
    return groups;
  }

  static List<InboxNote> _seedNotes(DateTime now) {
    return <InboxNote>[
      InboxNote(
        id: 'n01',
        content: '想学做一道新的意面酱，周末试试番茄加罗勒的搭配。',
        createdAt: now.subtract(const Duration(minutes: 40)),
        category: '想法',
      ),
      InboxNote(
        id: 'n02',
        content: '给相机买一块备用电池。',
        createdAt: now.subtract(const Duration(hours: 4)),
        category: '待办',
      ),
      InboxNote(
        id: 'n03',
        content: '整理《深度工作》的读书笔记，挑出三条可以马上用的方法。',
        createdAt: now.subtract(const Duration(days: 1, hours: 2)),
        category: '待办',
      ),
      InboxNote(
        id: 'n04',
        content: '周末去植物园拍一组照片，光线好的时候出发。',
        createdAt: now.subtract(const Duration(days: 2)),
        category: '灵感',
      ),
    ];
  }

  /// 演示用的专注记录：**只给 `AppState.demo()` 用**。
  ///
  /// 正式运行时统计页面只读 SQLite 里的真实记录，全新安装应当是空状态，
  /// 不会写入这些数据。
  static List<FocusSession> _seedSessions(DateTime today) {
    // (距今天数, 分钟数)
    const List<(int, int)> records = <(int, int)>[
      (0, 35),
      (0, 25),
      (0, 25),
      (1, 50),
      (1, 25),
      (2, 45),
      (2, 30),
      (3, 60),
      (3, 40),
      (4, 25),
      (4, 25),
      (5, 55),
      (5, 30),
      (6, 40),
      (6, 20),
    ];

    final List<FocusSession> result = <FocusSession>[];
    for (int i = 0; i < records.length; i++) {
      final DateTime day = today.subtract(Duration(days: records[i].$1));
      final int minutes = records[i].$2;
      final DateTime start = DateTime(
        day.year,
        day.month,
        day.day,
        9 + (i % 6),
        (i * 7) % 50,
      );
      result.add(
        FocusSession(
          id: 'fs_demo_${start.millisecondsSinceEpoch}',
          taskTitleSnapshot: minutes >= 40 ? '深度工作' : '学习',
          mode: minutes >= 45 ? TimerMode.pomodoro : TimerMode.countdown,
          startedAt: start,
          endedAt: start.add(Duration(minutes: minutes)),
          actualFocusSeconds: minutes * 60,
          targetSeconds: minutes * 60,
          completionReason: FocusEndReason.targetReached,
          createdAt: start.add(Duration(minutes: minutes)),
        ),
      );
    }
    return result;
  }
}
