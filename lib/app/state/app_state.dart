import '../../features/plans/r2/recurrence/recurrence_engine.dart';
import '../../features/plans/r2/recurrence/series_revisions.dart';
import '../../features/plans/r2/recurrence/completion_recurrence.dart';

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
import '../../data/repositories/sqlite_plan_repository.dart';
import '../../data/repositories/sqlite_note_repository.dart';
import '../../data/r2/inbox_promotion.dart';
import '../../features/reminders/r2/notice_projection.dart';
import '../../data/repositories/task_repository.dart';
import '../../data/repositories/timer_group_repository.dart';
import '../../data/sync/sync_snapshot.dart';
import '../../data/sync/sync_store.dart';
import '../../features/statistics/domain/focus_stats.dart';
import '../../features/timer/domain/timer_mode.dart';
import '../../shared/models/focus_session.dart';
import '../../shared/models/inbox_note.dart';
import '../../shared/models/plan_entry.dart';
import '../../shared/models/plan_reminder.dart';
import '../../shared/models/quadrant.dart';
import '../../shared/models/sample_content.dart';
import '../../shared/models/task_item.dart';
import '../../shared/models/task_timer_config.dart';
import '../../shared/models/timer_group.dart';
import '../../shared/utils/random_id.dart';


enum OlderPlanBatchAction { complete, abandon, skip }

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
  );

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
    );
  }

  /// 使用指定仓储构造（供本地持久化、或测试替换实现）
  factory AppState.withRepositories({
    required TaskRepository taskRepository,
    required NoteRepository noteRepository,
    PlanRepository? planRepository,
    TimerGroupRepository? timerGroupRepository,
    FocusSessionRepository? sessionRepository,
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
  int get syncWireVersion => _syncStore?.wireVersion ?? 1;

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
  bool get r2BackupAvailable => _backupService?.r2 == true;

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

  DateTime _localDay(DateTime date) => DateUtils.dateOnly(date.toLocal());

  DateTime _withDay(DateTime time, DateTime day) {
    final clock = time.toLocal();
    return DateTime(
      day.year,
      day.month,
      day.day,
      clock.hour,
      clock.minute,
      clock.second,
      clock.millisecond,
      clock.microsecond,
    );
  }

  DateTime _nextDay(DateTime day) => DateTime(day.year, day.month, day.day + 1);

  PlanEntry _occurrence(PlanEntry root, DateTime day, {int? ordinal}) {
    final series = ordinal == null ? _versionOn(root, day) : root;
    final baseDeadline = series.deadline?.toLocal();
    var deadline = baseDeadline;
    if (baseDeadline != null &&
        (series.recurrenceSpec != null ||
            series.reminderRules.any(
              (rule) => rule.basis == PlanReminderBasis.deadline,
            ))) {
      // Compute a civil-date offset, not a 24-hour duration across DST.
      final delta = RecurrenceEngine.civil(baseDeadline)
          .difference(RecurrenceEngine.civil(series.at))
          .inDays;
      deadline = _withDay(
        baseDeadline,
        DateTime(day.year, day.month, day.day + delta),
      );
    }
    return series.copyWith(
      deadline: deadline,
      id: ordinal == null
          ? PlanEntry.occurrenceId(series.id, day)
          : PlanEntry.chainOccurrenceId(series.id, ordinal),
      chainOrdinal: ordinal,
      status: PlanStatus.pending,
      at: _withDay(series.at, day),
      seriesId: series.id,
      occurrenceDay: day,
      recurrenceSpec: null,
      seriesRevisions: null,
      seriesStopsOn: null,
      seriesArchived: false,
      reminderRules: (ordinal != null ? ordinal != 1 : day != series.day)
          ? [
              for (final rule in series.reminderRules)
                if (rule.basis != PlanReminderBasis.absolute) rule,
            ]
          : null,
    );
  }

  bool _isSeries(PlanEntry plan) =>
      plan.schedule == PlanSchedule.daily && !plan.isOccurrence;

  RecurrenceRule? _fixedRule(PlanEntry template) {
    final raw = template.recurrenceSpec;
    if (raw == null)
      return RecurrenceRule(frequency: RecurrenceFrequency.daily);
    try {
      final rule = RecurrenceRule.decode(raw);
      return rule.frequency != RecurrenceFrequency.afterCompletion &&
              RecurrenceEngine.validate(rule, template.at) == null
          ? rule
          : null;
    } catch (_) {
      // Unsupported persisted rules never silently expand as legacy daily.
      return null;
    }
  }

  PlanEntry _versionOn(PlanEntry root, DateTime day) {
    if (root.seriesRevisions == null) return root;
    final key = _localDay(day);
    for (final window in SeriesRevisions.windows(root)) {
      if ((window.from == null || !key.isBefore(window.from!)) &&
          (window.until == null || key.isBefore(window.until!))) {
        return window.template;
      }
    }
    return root;
  }

  /// Presentation uses the same version as date, rule and reminder projection.
  PlanEntry? planRuleTemplate(PlanEntry plan) {
    if (!plan.isOccurrence) return plan;
    final root = planSeriesById(plan.id);
    if (root == null) return null;
    if (plan.chainOrdinal case final ordinal?) {
      return ChainRevisions.atOrdinal(root, ordinal);
    }
    return _versionOn(root, plan.occurrenceDay!);
  }

  Iterable<RecurrenceOccurrence> _windowBetween(
    SeriesWindow window,
    DateTime start,
    DateTime end,
  ) sync* {
    final lower = window.from != null && start.isBefore(window.from!)
        ? window.from!
        : start;
    final upper = window.until != null && end.isAfter(window.until!)
        ? window.until!
        : end;
    final rule = _fixedRule(window.template);
    if (rule != null && upper.isAfter(lower)) {
      yield* RecurrenceEngine.between(
        rule,
        window.template.at,
        start: lower,
        end: upper,
      );
    }
  }

  Iterable<RecurrenceOccurrence> _fixedBetween(
    PlanEntry template,
    DateTime start,
    DateTime end,
  ) sync* {
    if (template.seriesArchived || _fixedRule(template) == null) return;
    final cutoff = template.seriesStopsOn;
    final upper = cutoff != null && cutoff.isBefore(end) ? cutoff : end;
    for (final window in SeriesRevisions.windows(template)) {
      yield* _windowBetween(window, start, upper);
    }
  }

  List<PlanEntry> _sortPlans(Iterable<PlanEntry> plans) {
    final result = plans.toList()
      ..sort((a, b) {
        final byTime = a.at.compareTo(b.at);
        return byTime == 0 ? a.id.compareTo(b.id) : byTime;
      });
    return List<PlanEntry>.unmodifiable(result);
  }

  /// Scheduled plans in [start, end), including daily occurrences. Templates
  /// are never inserted just to display a calendar. Only manual exceptions
  /// are stored as rows, independently of other days.
  List<PlanEntry> plansBetween(DateTime start, DateTime end) {
    if (!end.isAfter(start)) return const <PlanEntry>[];
    final stored = _planRepository.readAll();
    final templates = <String, PlanEntry>{
      for (final plan in stored)
        if (_isSeries(plan)) plan.id: plan,
    };
    final exceptions = <String, PlanEntry>{
      for (final plan in stored)
        if (plan.isOccurrence) plan.id: plan,
    };
    bool within(PlanEntry plan) =>
        !plan.at.isBefore(start) && plan.at.isBefore(end);
    final result = <PlanEntry>[
      for (final plan in stored)
        if (!_isSeries(plan) &&
            !plan.isExcluded &&
            (!plan.isOccurrence || templates.containsKey(plan.seriesId)) &&
            within(plan))
          plan,
    ];
    final lower = _localDay(start);
    final upper = _localDay(end);
    for (final template in templates.values) {
      for (final candidate in _fixedBetween(template, lower, _nextDay(upper))) {
        final day = candidate.originalDay;
        final id = PlanEntry.occurrenceId(template.id, day);
        if (!exceptions.containsKey(id)) {
          final occurrence = _occurrence(template, day);
          if (within(occurrence)) result.add(occurrence);
        }
      }
    }
    return _sortPlans(result);
  }

  Iterable<R2Notice> planNoticesDueBetween(DateTime start, DateTime end) sync* {
    final stored = _planRepository.readAll();
    final templates = {
      for (final plan in stored)
        if (_isSeries(plan)) plan.id: plan,
    };
    final recorded = {
      for (final plan in stored)
        if (plan.isOccurrence) plan.id,
    };
    for (final plan in stored) {
      if (_isSeries(plan)) {
        if (plan.seriesArchived || _fixedRule(plan) == null) continue;
        final candidateDays = <DateTime>{};
        for (final window in SeriesRevisions.windows(plan)) {
          final version = window.template;
          for (final rule in version.effectiveReminderRules) {
          if (!rule.isValid) continue;
          if (rule.basis == PlanReminderBasis.absolute) {
            final at = rule.at!;
            if (!at.isBefore(start) && at.isBefore(end)) {
              candidateDays.addAll(
                _windowBetween(
                  window,
                  version.day,
                  _nextDay(version.day),
                ).map((item) => item.originalDay),
              );
            }
            continue;
          }
          final offset = Duration(minutes: rule.minutes!);
          var lower = _localDay(start.add(offset));
          var upper = _nextDay(_localDay(end.add(offset)));
          if (rule.basis == PlanReminderBasis.deadline) {
            final deadline = version.deadline;
            if (deadline == null) continue;
            final days = RecurrenceEngine.civil(deadline)
                .difference(RecurrenceEngine.civil(version.at))
                .inDays;
            lower = DateTime(lower.year, lower.month, lower.day - days);
            upper = DateTime(upper.year, upper.month, upper.day - days);
          }
          candidateDays.addAll(
            _windowBetween(window, lower, upper).map((item) => item.originalDay),
          );
        }
        }
        for (final day in candidateDays) {
          if ((plan.seriesStopsOn != null && !day.isBefore(plan.seriesStopsOn!)) ||
              recorded.contains(PlanEntry.occurrenceId(plan.id, day))) continue;
          yield* r2PlanNotices(_occurrence(plan, day), start: start, end: end);
        }
      } else if (!plan.isOccurrence || templates.containsKey(plan.seriesId)) {
        final template = templates[plan.seriesId];
        final cutoff = template?.seriesStopsOn;
        if (template?.seriesArchived == true ||
            (cutoff != null && !plan.occurrenceDay!.isBefore(cutoff))) continue;
        yield* r2PlanNotices(plan, start: start, end: end);
      }
    }
  }

  List<PlanEntry> plansOn(DateTime day) {
    final date = _localDay(day);
    return plansBetween(date, _nextDay(date));
  }

  List<PlanEntry> get todayPlans => plansOn(today);

  /// Materialized records only; search must not generate years of instances.
  List<PlanEntry> get searchablePlanRecords => List.unmodifiable(
    _planRepository.readAll().where((plan) => !plan.isExcluded && !plan.seriesArchived),
  );

  /// Pending dated work and hard deadlines due by the requested local day.
  /// Historical untouched recurring work contributes at most one previous
  /// occurrence per series; explicitly recorded work keeps its own identity.
  List<PlanEntry> pendingPlannerItems(DateTime date) {
    final day = _localDay(date);
    final end = _nextDay(day);
    final stored = _planRepository.readAll();
    final templates = <String, PlanEntry>{
      for (final plan in stored)
        if (_isSeries(plan)) plan.id: plan,
    };
    final recordedIds = {for (final plan in stored) plan.id};
    final result = <String, PlanEntry>{
      for (final plan in plansOn(day))
        if (plan.status == PlanStatus.pending) plan.id: plan,
    };
    for (final plan in stored) {
      if (!_isSeries(plan) &&
          plan.status == PlanStatus.pending &&
          !plan.isExcluded &&
          (!plan.isOccurrence || templates.containsKey(plan.seriesId)) &&
          (plan.at.isBefore(end) ||
              (plan.effectiveDeadline?.isBefore(end) ?? false))) {
        result[plan.id] = plan;
      }
    }
    for (final template in templates.values) {
      final anchor = template.day;
      if (template.recurrenceSpec != null || template.seriesRevisions != null ||
          template.seriesStopsOn != null || template.seriesArchived) {
        DateTime? latest;
        for (final candidate in _fixedBetween(template, anchor, day)) {
          if (!recordedIds.contains(
            PlanEntry.occurrenceId(template.id, candidate.originalDay),
          )) {
            latest = candidate.originalDay;
          }
        }
        if (latest != null) {
          final id = PlanEntry.occurrenceId(template.id, latest);
          result[id] = _occurrence(template, latest);
        }
        continue;
      }
      var previous = DateTime(day.year, day.month, day.day - 1);
      while (!previous.isBefore(anchor)) {
        final id = PlanEntry.occurrenceId(template.id, previous);
        if (!recordedIds.contains(id)) {
          result[id] = _occurrence(template, previous);
          break;
        }
        previous = DateTime(previous.year, previous.month, previous.day - 1);
      }
    }
    return _sortPlans(result.values);
  }

  List<PlanEntry> get overduePendingPlans =>
      overduePlannerItems(DateTime.now());

  List<PlanEntry> overduePlannerItems(DateTime now) {
    final day = _localDay(now);
    return _sortPlans(
      pendingPlannerItems(day).where((plan) => plan.isOverdueAt(now)),
    );
  }

  int get todayPlanCount =>
      todayPlans.where((plan) => plan.status != PlanStatus.abandoned).length;

  int get doneTodayPlanCount => todayPlans.where((plan) => plan.isDone).length;

  double get todayPlanProgress {
    final total = todayPlanCount;
    return total == 0 ? 0 : doneTodayPlanCount / total;
  }

  /// Historical one-offs and recorded recurrence instances plus the current
  /// natural occurrence (where there is one), never an infinite projection.
  List<PlanEntry> get _plannerRegister {
    final stored = _planRepository.readAll();
    final ids = {
      for (final plan in stored)
        if (_isSeries(plan)) plan.id,
    };
    final byId = <String, PlanEntry>{
      for (final plan in stored)
        if (!_isSeries(plan) &&
            !plan.isExcluded &&
            (!plan.isOccurrence || ids.contains(plan.seriesId)))
          plan.id: plan,
      for (final plan in todayPlans) plan.id: plan,
    };
    return byId.values.toList(growable: false);
  }

  List<PlanEntry> plansInQuadrant(Quadrant quadrant) => _sortPlans(
    _plannerRegister.where(
      (plan) =>
          plan.quadrant == quadrant && plan.status != PlanStatus.abandoned,
    ),
  );

  bool hasPlansOn(DateTime day) => plansOn(day).isNotEmpty;

  int get planCount => _plannerRegister
      .where((plan) => plan.status != PlanStatus.abandoned)
      .length;

  int get donePlanCount => _plannerRegister.where((plan) => plan.isDone).length;

  double get planProgress {
    final total = planCount;
    return total == 0 ? 0 : donePlanCount / total;
  }

  PlanEntry? planById(String id) {
    final existing = _planRepository.findById(id);
    if (existing != null) {
      if (existing.isExcluded || existing.seriesArchived ||
          (existing.isOccurrence && planSeriesById(id) == null))
        return null;
      return existing;
    }
    final key = PlanEntry.parseOccurrenceId(id);
    if (key == null) return null;
    final series = planSeriesById(id);
    if (series == null ||
        !_fixedBetween(series, key.day, _nextDay(key.day)).iterator.moveNext())
      return null;
    return _occurrence(series, key.day);
  }

  PlanEntry? planSeriesById(String id) {
    final seriesId =
        PlanEntry.parseChainOccurrenceId(id)?.seriesId ??
        PlanEntry.parseOccurrenceId(id)?.seriesId ??
        id;
    final series = _planRepository.findById(seriesId);
    return series != null && _isSeries(series) ? series : null;
  }

  void _writePlan(PlanEntry plan) {
    if (_planRepository.findById(plan.id) == null) {
      _planRepository.insert(plan);
    } else {
      _planRepository.update(plan);
    }
  }

  bool setPlanStatus(String id, PlanStatus status) {
    final plan = planById(id);
    if (plan == null || _isSeries(plan) || plan.chainOrdinal != null)
      return false;
    if (plan.status != status) {
      _writePlan(plan.copyWith(status: status));
      notifyListeners();
    }
    return true;
  }


  /// Freeze exactly the older pending entries represented by the Home group.
  /// Completion-based chains need their step-by-step successor decisions.
  bool canBatchOlderPlan(
    PlanEntry plan,
    OlderPlanBatchAction action, {
    required DateTime now,
    String? activePlanId,
  }) =>
      plan.id != activePlanId &&
      plan.chainOrdinal == null &&
      !_isSeries(plan) &&
      !plan.isExcluded &&
      plan.status == PlanStatus.pending &&
      plan.day.isBefore(today) &&
      !plan.isOverdueAt(now) &&
      (action != OlderPlanBatchAction.skip || plan.isOccurrence);

  bool _sameStoredPlan(PlanEntry left, PlanEntry right) {
    final a = SqlitePlanRepository.toDatabaseRow(left);
    final b = SqlitePlanRepository.toDatabaseRow(right);
    return a.entries.every((entry) => b[entry.key] == entry.value);
  }

  Future<bool> commitOlderPlanBatch({
    required List<PlanEntry> expected,
    required OlderPlanBatchAction action,
    required DateTime scopeDay,
    required DateTime now,
    String? activePlanId,
  }) async {
    final repository = _planRepository;
    if (repository is! SqlitePlanRepository ||
        expected.isEmpty ||
        !DateUtils.isSameDay(today, scopeDay) ||
        !DateUtils.isSameDay(today, now) ||
        expected.map((plan) => plan.id).toSet().length != expected.length) {
      return false;
    }
    final current = {
      for (final plan in pendingPlannerItems(today)) plan.id: plan,
    };
    final roots = <String, PlanEntry>{};
    final changes = <CommittedPlanTransition>[];
    for (final preview in expected) {
      final plan = current[preview.id];
      if (plan == null ||
          !_sameStoredPlan(plan, preview) ||
          !canBatchOlderPlan(
            plan,
            action,
            now: now,
            activePlanId: activePlanId,
          )) {
        return false;
      }
      if (plan.isOccurrence) {
        final root = planSeriesById(plan.id);
        if (root == null) return false;
        roots[root.id] = root;
      }
      changes.add(
        CommittedPlanTransition(
          id: plan.id,
          before: repository.findById(plan.id),
          after: switch (action) {
            OlderPlanBatchAction.complete =>
              plan.copyWith(status: PlanStatus.completed),
            OlderPlanBatchAction.abandon =>
              plan.copyWith(status: PlanStatus.abandoned),
            OlderPlanBatchAction.skip => plan.copyWith(skipped: true),
          },
        ),
      );
    }

    try {
      final applied = await repository.commitTransitions([
        for (final root in roots.values)
          CommittedPlanTransition(id: root.id, before: root, after: root),
        ...changes,
      ]);
      if (applied) notifyListeners();
      return applied;
    } catch (_) {
      return false;
    }
  }

  bool completePlan(String id) => setPlanStatus(id, PlanStatus.completed);
  bool abandonPlan(String id) => setPlanStatus(id, PlanStatus.abandoned);

  bool? togglePlan(String id) {
    final plan = planById(id);
    if (plan == null) return null;
    final next = plan.isDone ? PlanStatus.pending : PlanStatus.completed;
    if (!setPlanStatus(id, next)) return null;
    return next == PlanStatus.completed;
  }

  /// An idempotent exclusion, independent of the workflow status. Keeping the
  /// original occurrence key prevents regeneration by calendar or reminder
  /// projections after restart, without manufacturing abandoned history.
  Future<bool> skipPlanOccurrence(String id) async {
    final stored = _planRepository.findById(id);
    if (stored?.skipped == true && stored?.suppressed == false) return true;
    final occurrence = planById(id);
    if (occurrence == null ||
        !occurrence.isOccurrence ||
        occurrence.status != PlanStatus.pending) {
      return false;
    }
    if (occurrence.chainOrdinal != null) {
      final result = await changeCompletionOccurrence(id, CompletionAction.skip);
      return result == CompletionEffect.generate ||
          result == CompletionEffect.end ||
          _planRepository.findById(id)?.skipped == true;
    }
    final skipped = occurrence.copyWith(skipped: true);
    final repository = _planRepository;
    if (repository is SqlitePlanRepository) {
      final series = planSeriesById(id);
      if (series == null) return false;
      final applied = await repository.commitTransitions([
        CommittedPlanTransition(id: series.id, before: series, after: series),
        CommittedPlanTransition(id: id, before: stored, after: skipped),
      ]);
      if (!applied) return repository.findById(id)?.skipped == true;
    } else {
      _writePlan(skipped);
    }
    notifyListeners();
    return true;
  }

  /// Undo an exclusion only, not a delete, without creating a second active
  /// completion chain when a successor already owns historical records.
  Future<bool> restoreSkippedPlanOccurrence(String id) async {
    final record = _planRepository.findById(id);
    if (record == null || !record.skipped || record.suppressed) return false;
    if (record.chainOrdinal != null) {
      final result = await changeCompletionOccurrence(id, CompletionAction.restore);
      return result == CompletionEffect.restore ||
          result == CompletionEffect.restoreAndWithdraw;
    }
    final series = planSeriesById(id);
    if (series == null) return false;
    final restored = record.copyWith(skipped: false);
    final repository = _planRepository;
    if (repository is SqlitePlanRepository) {
      final applied = await repository.commitTransitions([
        CommittedPlanTransition(id: series.id, before: series, after: series),
        CommittedPlanTransition(id: id, before: record, after: restored),
      ]);
      if (!applied) return false;
    } else {
      _writePlan(restored);
    }
    notifyListeners();
    return true;
  }

  /// Other active occurrences of the same series on this local date.
  List<PlanEntry> planRescheduleConflicts(String id, DateTime date) {
    final plan = planById(id);
    if (plan == null || !plan.isOccurrence) return const <PlanEntry>[];
    return _sortPlans(
      plansOn(date).where(
        (candidate) =>
            candidate.id != id &&
            candidate.seriesId == plan.seriesId &&
            candidate.status != PlanStatus.abandoned,
      ),
    );
  }

  /// Move only the working day, retaining time, deadline and original identity.
  bool reschedulePlan(String id, DateTime date, {bool allowConflict = false}) {
    final plan = planById(id);
    if (plan == null || _isSeries(plan) || plan.status != PlanStatus.pending) {
      return false;
    }
    final day = _localDay(date);
    if (day == plan.day) return true;
    if (!allowConflict && planRescheduleConflicts(id, day).isNotEmpty) {
      throw StateError(
        'Another occurrence of this series is on the target day.',
      );
    }
    return updatePlan(id, at: _withDay(plan.at, day));
  }

  /// Commit only this scheduled plan and capture the exact stored state for undo.
  /// For a formerly projected instance, undo removes the new exception rather
  /// than leaving an unneeded override that would block later template edits.
  Future<Future<bool> Function()?> movePlanWithUndo(
    PlanEntry expected,
    DateTime target, {
    required bool allowConflict,
  }) async {
    final before = planById(expected.id);
    if (before == null || before != expected || _isSeries(before) ||
        before.status != PlanStatus.pending ||
        (!allowConflict && planRescheduleConflicts(expected.id, target).isNotEmpty)) {
      return null;
    }
    final repo = _planRepository;
    if (repo is! SqlitePlanRepository) {
      if (!updatePlan(expected.id, at: target)) return null;
      final moved = planById(expected.id);
      return () async => moved != null && planById(expected.id) == moved &&
          updatePlan(expected.id, at: expected.at);
    }
    final stored = repo.findById(expected.id);
    final staged = <PlanEntry>[];
    if (!updatePlan(expected.id, at: target, staged: staged)) return null;
    if (staged.isEmpty) return () async => true;
    final next = staged.single;
    final root = before.isOccurrence ? planSeriesById(expected.id) : null;
    try {
      final applied = await repo.commitTransitions([
        if (root != null)
          CommittedPlanTransition(id: root.id, before: root, after: root),
        CommittedPlanTransition(id: next.id, before: stored, after: next),
      ]);
      if (!applied) return null;
      notifyListeners();
    } catch (_) {
      return null;
    }
    return () async {
      try {
        final applied = await repo.commitTransitions([
          if (root != null)
            CommittedPlanTransition(id: root.id, before: root, after: root),
          CommittedPlanTransition(id: next.id, before: next, after: stored),
        ]);
        if (applied) notifyListeners();
        return applied;
      } catch (_) {
        return false;
      }
    };
  }
  /// Legacy one-day action retains its ability to keep both occurrences.
  bool postponePlan(String id) {
    final plan = planById(id);
    return plan != null &&
        reschedulePlan(id, _nextDay(plan.day), allowConflict: true);
  }

  bool addPlan({
    required String title,
    required DateTime at,
    String note = '',
    Quadrant quadrant = Quadrant.importantNotUrgent,
    PlanSchedule schedule = PlanSchedule.single,
    DateTime? deadline,
    bool? deadlineHasTime,
  }) =>
      createPlan(
        title: title,
        at: at,
        note: note,
        quadrant: quadrant,
        schedule: schedule,
        deadline: deadline,
        deadlineHasTime: deadlineHasTime,
      ) !=
      null;

  PlanEntry? createPlan({
    String? id,
    required String title,
    required DateTime at,
    String note = '',
    Quadrant quadrant = Quadrant.importantNotUrgent,
    PlanSchedule schedule = PlanSchedule.single,
    DateTime? deadline,
    bool? deadlineHasTime,
  }) {
    final plan = _draftPlan(
      id: id,
      title: title,
      at: at,
      note: note,
      quadrant: quadrant,
      schedule: schedule,
      deadline: deadline,
      deadlineHasTime: deadlineHasTime,
    );
    if (plan == null) return null;
    _planRepository.insert(plan);
    notifyListeners();
    return plan;
  }

  Future<PlanEntry?> createPlanCommitted({
    String? id,
    required String title,
    required DateTime at,
    String note = '',
    Quadrant quadrant = Quadrant.importantNotUrgent,
    PlanSchedule schedule = PlanSchedule.single,
    DateTime? deadline,
    bool? deadlineHasTime,
    RecurrenceRule? recurrence,
    int? reminderMinutes,
    List<PlanReminder> reminderRules = const [],
    InboxNote? originatingNote,
  }) async {
    final repository = _planRepository;
    if (repository is! SqlitePlanRepository) return null;
    final plan = _draftPlan(
      id: id,
      title: title,
      at: at,
      note: note,
      quadrant: quadrant,
      schedule: schedule,
      deadline: deadline,
      deadlineHasTime: deadlineHasTime,
    );
    if (plan == null ||
        (reminderMinutes != null &&
            (reminderMinutes < 0 || reminderMinutes > 525600)))
      return null;
    if (reminderRules.any(
      (rule) =>
          !rule.isValid ||
          (rule.basis == PlanReminderBasis.deadline && plan.deadline == null),
    )) {
      return null;
    }
    if (recurrence != null &&
        (schedule != PlanSchedule.daily ||
            RecurrenceEngine.validate(recurrence, at) != null))
      return null;
    final saved = plan.copyWith(
      recurrenceSpec: recurrence?.encode(),
      reminderMinutes: reminderRules.isEmpty ? reminderMinutes : null,
      reminderRules: reminderRules.toSet().toList(),
    );
    if (originatingNote != null) {
      final notes = _noteRepository;
      if (notes is! SqliteNoteRepository) return null;
      final result = await repository.promoteNoteCommitted(
        notes,
        originatingNote,
        saved,
        firstOccurrence:
            recurrence?.frequency == RecurrenceFrequency.afterCompletion
            ? _occurrence(saved, saved.day, ordinal: 1)
            : null,
      );
      if (result.code != R2InboxPromotionCode.applied &&
          result.code != R2InboxPromotionCode.replayed)
        return null;
    } else if (recurrence?.frequency == RecurrenceFrequency.afterCompletion) {
      final first = _occurrence(saved, saved.day, ordinal: 1);
      final applied = await repository.commitTransitions([
        CommittedPlanTransition(id: saved.id, before: null, after: saved),
        CommittedPlanTransition(id: first.id, before: null, after: first),
      ]);
      if (!applied) return null;
    } else {
      await repository.insertCommitted(saved);
    }
    notifyListeners();
    return saved;
  }

  /// All completion-based actions go through a guarded transaction so the
  /// visible history never changes without the matching successor update.
  Future<CompletionEffect> changeCompletionOccurrence(
    String id,
    CompletionAction action, {
    DateTime? now,
    DateTime? nextDay,
    bool stopOnAbandon = false,
    bool restoreIndependent = false,
  }) async {
    final repo = _planRepository;
    final saved = repo.findById(id);
    final current = action == CompletionAction.restore &&
            saved?.skipped == true &&
            saved?.suppressed == false
        ? saved
        : planById(id);
    final ordinal = current?.chainOrdinal;
    final series = current == null ? null : planSeriesById(id);
    if (repo is! SqlitePlanRepository ||
        current == null ||
        ordinal == null ||
        series == null || series.seriesArchived)
      return CompletionEffect.invalid;
    final version = ChainRevisions.atOrdinal(
      series,
      action == CompletionAction.restore ? ordinal : ordinal + 1,
    );
    final spec = version.recurrenceSpec;
    if (spec == null) return CompletionEffect.invalid;
    final RecurrenceRule rule;
    try {
      rule = RecurrenceRule.decode(spec);
    } catch (_) {
      return CompletionEffect.invalid;
    }
    if (action != CompletionAction.restore &&
            current.status != PlanStatus.pending ||
        action == CompletionAction.restore &&
            current.status == PlanStatus.pending &&
            !current.skipped) {
      return CompletionEffect.invalid;
    }
    final successorId = PlanEntry.chainOccurrenceId(series.id, ordinal + 1);
    final successor = repo.findById(successorId);
    final recorded =
        successor != null &&
        (_sessionRepository.readAll().any(
              (session) => session.planLink?.planId == successor.id,
            ) ||
            successor.chainTouched ||
            successor.status != PlanStatus.pending ||
            successor.isExcluded ||
            repo.findById(
                  PlanEntry.chainOccurrenceId(series.id, ordinal + 2),
                ) !=
                null);
    var outcome = CompletionRecurrence.decide(
      rule: rule,
      anchor: version.at,
      current: RecurrenceOccurrence(
        current.occurrenceDay!,
        current.at,
        ordinal,
      ),
      action: action,
      completedAt: now ?? DateTime.now(),
      abandonNextDay: nextDay,
      abandonStops: stopOnAbandon,
      successorState: successor == null
          ? SuccessorState.none
          : (recorded ? SuccessorState.recorded : SuccessorState.untouched),
    );
    if (outcome.effect == CompletionEffect.historyConflict) {
      if (!restoreIndependent ||
          successor == null ||
          action != CompletionAction.restore) {
        return outcome.effect;
      }
      // A separately restored one-off does not reopen a second active branch.
      // Stable ID makes retrying the decision idempotent.
      final copyId = 'r2-independent-${Uri.encodeComponent(id)}';
      if (repo.findById(copyId) != null) return CompletionEffect.restore;
      final copy = PlanEntry(
        id: copyId,
        title: current.title,
        at: current.at,
        note: current.note,
        quadrant: current.quadrant,
        schedule: current.deadline == null
            ? PlanSchedule.single
            : PlanSchedule.deadline,
        deadline: current.deadline,
        deadlineHasTime: current.deadlineHasTime,
        reminderMinutes: current.reminderMinutes,
        reminderRules: current.reminderRules,
        createdAt: now ?? DateTime.now(),
      );
      final applied = await repo.commitTransitions([
        CommittedPlanTransition(
          id: current.id,
          before: current,
          after: current,
        ),
        CommittedPlanTransition(
          id: successor.id,
          before: successor,
          after: successor,
        ),
        CommittedPlanTransition(id: copy.id, before: null, after: copy),
      ]);
      if (applied) notifyListeners();
      return applied
          ? CompletionEffect.restore
          : CompletionEffect.historyConflict;
    }
    if (outcome.effect == CompletionEffect.invalid ||
        outcome.effect == CompletionEffect.requiresAbandonChoice)
      return outcome.effect;
    final status = switch (action) {
      CompletionAction.restore || CompletionAction.skip => PlanStatus.pending,
      CompletionAction.complete => PlanStatus.completed,
      _ => PlanStatus.abandoned,
    };
    final cutoff = series.seriesStopsOn;
    if (cutoff != null && outcome.successor != null &&
        !outcome.successor!.originalDay.isBefore(cutoff)) {
      outcome = const CompletionDecision(CompletionEffect.end);
    }
    final generated = outcome.successor;
    final applied = await repo.commitTransitions([
      CommittedPlanTransition(id: series.id, before: series, after: series),
      CommittedPlanTransition(
        id: current.id,
        before: current,
        after: current.copyWith(
          status: status,
          skipped: action == CompletionAction.skip,
          chainTouched: true,
        ),
      ),
      if (generated != null)
        CommittedPlanTransition(
          id: successorId,
          before: null,
          after: _occurrence(
            version,
            generated.originalDay,
            ordinal: generated.ordinal,
          ),
        ),
      if (outcome.effect == CompletionEffect.restoreAndWithdraw &&
          successor != null)
        CommittedPlanTransition(
          id: successor.id,
          before: successor,
          after: null,
        ),
    ]);
    if (applied) notifyListeners();
    return applied ? outcome.effect : CompletionEffect.historyConflict;
  }

  Future<bool> undoCommittedInboxPromotion(String planId) async {
    final plans = _planRepository;
    final notes = _noteRepository;
    if (plans is! SqlitePlanRepository || notes is! SqliteNoteRepository)
      return false;
    final result = await plans.undoNoteCommitted(notes, planId);
    if (result.code == R2InboxPromotionCode.undone) notifyListeners();
    return result.code == R2InboxPromotionCode.undone ||
        result.code == R2InboxPromotionCode.alreadyUndone;
  }

  PlanEntry? _draftPlan({
    required String? id,
    required String title,
    required DateTime at,
    required String note,
    required Quadrant quadrant,
    required PlanSchedule schedule,
    required DateTime? deadline,
    required bool? deadlineHasTime,
  }) {
    final trimmed = title.trim();
    if (trimmed.isEmpty ||
        (id != null &&
            (id.isEmpty ||
                PlanEntry.isReservedOccurrenceId(id) ||
                _planRepository.findById(id) != null))) {
      return null;
    }
    final hasDeadlineTime =
        deadlineHasTime ?? PlanEntry.inferDeadlineTime(deadline?.toLocal());
    if ((schedule == PlanSchedule.deadline && deadline == null) ||
        (schedule == PlanSchedule.single && deadline != null) ||
        (PlanEntry.dueMoment(deadline, hasDeadlineTime)?.isBefore(at) ??
            false)) {
      return null;
    }
    final plan = PlanEntry(
      id: id ?? randomId('plan'),
      title: trimmed,
      at: at.toLocal(),
      note: note.trim(),
      quadrant: quadrant,
      schedule: schedule,
      deadline: deadline?.toLocal(),
      deadlineHasTime: deadline != null && hasDeadlineTime,
      createdAt: DateTime.now(),
    );
    return plan;
  }

  static const _leaveDeadline = Object();

  /// Update one working entry. For generated IDs this materializes one
  /// exception; editing the entire daily pattern is always opt-in.
  bool updatePlan(
    String id, {
    String? title,
    DateTime? at,
    String? note,
    Quadrant? quadrant,
    PlanSchedule? schedule,
    Object? deadline = _leaveDeadline,
    bool? deadlineHasTime,
    List<PlanReminder>? reminderRules,
    List<PlanEntry>? staged,
  }) {
    final plan = planById(id);
    if (plan == null) return false;
    if (_isSeries(plan)) {
      if (schedule != null && schedule != PlanSchedule.daily) return false;
      return updatePlanSeries(
        id,
        title: title,
        at: at,
        note: note,
        quadrant: quadrant,
        deadline: deadline,
        deadlineHasTime: deadlineHasTime,
        reminderRules: reminderRules,
        staged: staged,
      );
    }
    final trimmed = title?.trim();
    if (trimmed != null && trimmed.isEmpty) return false;
    final nextSchedule = schedule ?? plan.schedule;
    final nextAt = (at ?? plan.at).toLocal();
    if (plan.isOccurrence && nextSchedule != PlanSchedule.daily) return false;
    if (!identical(deadline, _leaveDeadline) &&
        deadline != null &&
        deadline is! DateTime)
      return false;
    final nextDeadline = identical(deadline, _leaveDeadline)
        ? (nextSchedule != PlanSchedule.single ? plan.deadline : null)
        : (deadline as DateTime?)?.toLocal();
    final hasDeadlineTime =
        deadlineHasTime ??
        (nextDeadline == plan.deadline
            ? plan.deadlineHasTime
            : PlanEntry.inferDeadlineTime(nextDeadline));
    final nextRules = reminderRules?.toSet().toList();
    if (nextDeadline == null &&
        (nextRules ?? plan.effectiveReminderRules).any(
          (rule) => rule.basis == PlanReminderBasis.deadline,
        )) {
      return false;
    }
    final nextDue = PlanEntry.dueMoment(nextDeadline, hasDeadlineTime);
    if ((nextSchedule == PlanSchedule.deadline && nextDeadline == null) ||
        (nextSchedule == PlanSchedule.single && nextDeadline != null) ||
        (nextDue != null &&
            nextDue != plan.effectiveDeadline &&
            nextDue.isBefore(nextAt))) {
      return false;
    }
    final updated = plan.copyWith(
      title: trimmed,
      at: nextAt,
      note: note == plan.note ? note : note?.trim(),
      quadrant: quadrant,
      schedule: nextSchedule,
      deadline: nextDeadline,
      deadlineHasTime: nextDeadline != null && hasDeadlineTime,
      reminderMinutes: nextRules == null ? plan.reminderMinutes : null,
      reminderRules: nextRules,
      status: !plan.isOccurrence && nextSchedule == PlanSchedule.daily
          ? PlanStatus.pending
          : plan.status,
    );
    if (updated != plan) {
      void publish(PlanEntry entry) {
        if (staged == null) {
          _writePlan(entry);
        } else {
          staged.add(entry);
        }
      }
      publish(
        updated.chainOrdinal == null
            ? updated
            : updated.copyWith(chainTouched: true),
      );
      // A completed/abandoned one-off converted to daily retains its outcome
      // on the new series's first date, not on every projected day.
      if (!plan.isOccurrence &&
          nextSchedule == PlanSchedule.daily &&
          plan.status != PlanStatus.pending) {
        final first = _occurrence(updated, updated.day);
        publish(first.copyWith(status: plan.status));
      }
      if (staged == null) notifyListeners();
    }
    return true;
  }

  bool updatePlanSeries(
    String id, {
    String? title,
    DateTime? at,
    String? note,
    Quadrant? quadrant,
    Object? deadline = _leaveDeadline,
    bool? deadlineHasTime,
    List<PlanReminder>? reminderRules,
    RecurrenceRule? recurrence,
    List<PlanEntry>? staged,
  }) {
    final plan = planSeriesById(id);
    if (plan == null || plan.seriesArchived) return false;
    final trimmed = title?.trim();
    if (trimmed != null && trimmed.isEmpty) return false;
    if (!identical(deadline, _leaveDeadline) &&
        deadline != null &&
        deadline is! DateTime)
      return false;
    final nextAt = (at ?? plan.at).toLocal();
    if (recurrence != null || nextAt != plan.at.toLocal()) {
      final RecurrenceRule previous;
      try {
        previous = plan.recurrenceSpec == null
            ? RecurrenceRule(frequency: RecurrenceFrequency.daily)
            : RecurrenceRule.decode(plan.recurrenceSpec!);
      } catch (_) {
        return false;
      }
      final desired = recurrence ?? previous;
      // An active chain has sequence identity; changing recurrence families
      // requires a separate, explicit history-preserving conversion.
      if ((previous.frequency == RecurrenceFrequency.afterCompletion) !=
              (desired.frequency == RecurrenceFrequency.afterCompletion) ||
          RecurrenceEngine.validate(desired, nextAt) != null) return false;
      if (desired.frequency == RecurrenceFrequency.afterCompletion &&
          desired.count != null &&
          _planRepository.readAll().any((record) =>
              record.seriesId == plan.id &&
              (record.chainOrdinal ?? 0) > desired.count!)) return false;
    }
    final nextDeadline = identical(deadline, _leaveDeadline)
        ? plan.deadline
        : (deadline as DateTime?)?.toLocal();
    final hasDeadlineTime =
        deadlineHasTime ??
        (nextDeadline == plan.deadline
            ? plan.deadlineHasTime
            : PlanEntry.inferDeadlineTime(nextDeadline));
    final nextRules = reminderRules?.toSet().toList();
    if (nextDeadline == null &&
        (nextRules ?? plan.effectiveReminderRules).any(
          (rule) => rule.basis == PlanReminderBasis.deadline,
        )) {
      return false;
    }
    final nextDue = PlanEntry.dueMoment(nextDeadline, hasDeadlineTime);
    if (nextDue != null &&
        nextDue != plan.effectiveDeadline &&
        nextDue.isBefore(nextAt)) {
      return false;
    }
    var revisions = plan.seriesRevisions;
    if (recurrence != null && recurrence.encode() != plan.recurrenceSpec) {
      revisions = null;
    } else if (revisions != null) {
      // A global edit changes only explicitly modified fields in later
      // versions. Original boundaries, rule anchors and history stay stable.
      final scheduleClockChanged = nextAt.hour != plan.at.hour ||
          nextAt.minute != plan.at.minute ||
          nextAt.second != plan.at.second;
      final deadlineChanged = nextDeadline != plan.deadline ||
          hasDeadlineTime != plan.deadlineHasTime;
      try {
        if (_fixedRule(plan) != null && SeriesRevisions.windows(plan)
            .skip(1).any((window) => window.from!.isBefore(_localDay(nextAt)))) {
          return false;
        }
        final map = _fixedRule(plan) == null
            ? ChainRevisions.mapTemplates : SeriesRevisions.mapTemplates;
        revisions = map(plan, (version) {
          final versionAt =
              scheduleClockChanged ? _withDay(nextAt, version.day) : version.at;
          final offset = nextDeadline == null
              ? 0
              : RecurrenceEngine.civil(nextDeadline)
                  .difference(RecurrenceEngine.civil(nextAt)).inDays;
          final due = !deadlineChanged ? version.deadline : nextDeadline == null
              ? null
              : _withDay(nextDeadline, DateTime(version.day.year,
                  version.day.month, version.day.day + offset));
          final timed = deadlineChanged ? hasDeadlineTime : version.deadlineHasTime;
          if (((deadlineChanged || scheduleClockChanged) &&
                  (PlanEntry.dueMoment(due, timed)?.isBefore(versionAt) ?? false)) ||
              (due == null && (nextRules ?? version.effectiveReminderRules).any(
                  (rule) => rule.basis == PlanReminderBasis.deadline))) {
            throw const FormatException('Invalid propagated series fields');
          }
          return version.copyWith(
            title: trimmed == plan.title ? null : trimmed,
            note: note == null || note == plan.note ? null : note.trim(),
            at: versionAt,
            quadrant: quadrant == plan.quadrant ? null : quadrant,
            deadline: due,
            deadlineHasTime: due != null && timed,
            reminderRules: nextRules,
            reminderMinutes: nextRules == null ? version.reminderMinutes : null,
          );
        });
      } on FormatException {
        return false;
      }
    }
    final updated = plan.copyWith(
      title: trimmed,
      at: nextAt,
      note: note == plan.note ? note : note?.trim(),
      quadrant: quadrant,
      deadline: nextDeadline,
      deadlineHasTime: nextDeadline != null && hasDeadlineTime,
      reminderMinutes: nextRules == null ? plan.reminderMinutes : null,
      reminderRules: nextRules,
      recurrenceSpec: recurrence?.encode() ?? plan.recurrenceSpec,
      seriesRevisions: revisions,
    );
    final writes = <PlanEntry>[];
    if (updated != plan) writes.add(updated);
    if (writes.isNotEmpty && _fixedRule(plan) == null && plan.recurrenceSpec != null) {
      final linkedIds = {
        for (final session in _sessionRepository.readAll())
          if (session.planLink case final link?) link.planId,
      };
      for (final item in _planRepository.readAll()) {
        if (item.seriesId != plan.id || item.chainOrdinal == null ||
            item.status != PlanStatus.pending || item.chainTouched ||
            item.isExcluded || linkedIds.contains(item.id)) continue;
        final version = ChainRevisions.atOrdinal(updated, item.chainOrdinal!);
        final projected = _occurrence(version, item.day, ordinal: item.chainOrdinal);
        final movedClock = nextAt.hour != plan.at.hour ||
            nextAt.minute != plan.at.minute || nextAt.second != plan.at.second;
        final deadlineChanged = nextDeadline != plan.deadline ||
            hasDeadlineTime != plan.deadlineHasTime;
        final revised = item.copyWith(
          title: trimmed == null || trimmed == plan.title ? null : version.title,
          at: movedClock ? projected.at : item.at,
          note: note == null || note == plan.note ? null : version.note,
          quadrant: quadrant == null || quadrant == plan.quadrant
              ? null : version.quadrant,
          deadline: deadlineChanged ? projected.deadline : item.deadline,
          deadlineHasTime: deadlineChanged ? projected.deadlineHasTime : null,
          reminderRules: nextRules == null ? null : projected.reminderRules,
          reminderMinutes: nextRules == null ? item.reminderMinutes : null,
        );
        if ((movedClock || deadlineChanged) &&
            (revised.effectiveDeadline?.isBefore(revised.at) ?? false)) return false;
        if (revised != item) writes.add(revised);
      }
    }
    if (writes.isNotEmpty) {
      if (staged == null) {
        for (final entry in writes) {
          _writePlan(entry);
        }
        notifyListeners();
      } else {
        staged.addAll(writes);
      }
    }
    return true;
  }

  PlanEntry? fixedSeriesDraft(PlanEntry occurrence) {
    final root = planSeriesById(occurrence.id);
    final original = occurrence.occurrenceDay;
    if (root == null || original == null || occurrence.chainOrdinal != null) {
      return null;
    }
    final projected = _fixedBetween(root, original, _nextDay(original)).iterator;
    if (!projected.moveNext()) return null;
    final template = _versionOn(root, original);
    final projection = _occurrence(root, original);
    final rule = _fixedRule(template)!;
    final limit = rule.count;
    // Editing fields from the third instance of a five-count rule does not
    // silently extend it to five more. An explicit new count in the editor
    // can replace this remaining-count default.
    final recurrence = limit == null ? rule : RecurrenceRule(
      frequency: rule.frequency,
      interval: rule.interval,
      weekdays: rule.weekdays,
      monthlyPattern: rule.monthlyPattern,
      dayOfMonth: rule.dayOfMonth,
      nth: rule.nth,
      weekday: rule.weekday,
      monthOfYear: rule.monthOfYear,
      count: limit - projected.current.ordinal + 1,
    );
    return template.copyWith(
      at: projection.at,
      deadline: projection.deadline,
      recurrenceSpec: recurrence.encode(),
      reminderRules: projection.reminderRules,
      seriesRevisions: null,
    );
  }

  PlanEntry? completionSeriesDraft(PlanEntry occurrence) {
    final ordinal = occurrence.chainOrdinal;
    final root = planSeriesById(occurrence.id);
    if (ordinal == null || root == null || root.seriesArchived ||
        planById(occurrence.id) != occurrence ||
        occurrence.status != PlanStatus.pending ||
        _planRepository.findById(
          PlanEntry.chainOccurrenceId(root.id, ordinal + 1),
        ) != null) return null;
    final version = ChainRevisions.atOrdinal(root, ordinal);
    final raw = version.recurrenceSpec;
    if (raw == null) return null;
    final rule = RecurrenceRule.decode(raw);
    return version.copyWith(
      at: occurrence.at,
      deadline: occurrence.deadline,
      deadlineHasTime: occurrence.deadlineHasTime,
      recurrenceSpec: RecurrenceRule(
        frequency: RecurrenceFrequency.afterCompletion,
        interval: rule.interval,
        until: rule.until,
        count: rule.count == null ? null : rule.count! - ordinal + 1,
      ).encode(),
      reminderRules: occurrence.reminderRules,
      seriesRevisions: null,
      seriesStopsOn: null,
    );
  }

  /// Scope an edit by the current immutable ordinal. Only the pending tail
  /// and ungenerated successor defaults can be edited from this scope.
  Future<bool> saveCompletionSeriesRevision({
    required PlanEntry expectedSeries,
    required PlanEntry expectedOccurrence,
    required RecurrenceRule rule,
    required DateTime at,
    required String title,
    required String note,
    Quadrant? quadrant,
    required DateTime? deadline,
    required bool deadlineHasTime,
    List<PlanReminder>? reminderRules,
  }) async {
    final repo = _planRepository;
    final root = planSeriesById(expectedSeries.id);
    final ordinal = expectedOccurrence.chainOrdinal;
    final draft = completionSeriesDraft(expectedOccurrence);
    final start = at.toLocal();
    final due = deadline?.toLocal();
    final rules = reminderRules?.toSet().toList();
    if (repo is! SqlitePlanRepository || root == null ||
        root != expectedSeries || ordinal == null || draft == null ||
        rule.frequency != RecurrenceFrequency.afterCompletion ||
        RecurrenceEngine.validate(rule, start) != null ||
        title.trim().isEmpty ||
        (PlanEntry.dueMoment(due, deadlineHasTime)?.isBefore(start) ?? false) ||
        (rules ?? draft.effectiveReminderRules).any((rule) =>
          !rule.isValid || due == null && rule.basis == PlanReminderBasis.deadline))
      return false;
    final absoluteRule = RecurrenceRule(
      frequency: RecurrenceFrequency.afterCompletion,
      interval: rule.interval,
      until: rule.until,
      count: rule.count == null ? null : rule.count! + ordinal - 1,
    );
    final nextTemplate = draft.copyWith(
      at: start,
      title: title.trim(),
      note: note == draft.note ? note : note.trim(),
      quadrant: quadrant,
      deadline: due,
      deadlineHasTime: due != null && deadlineHasTime,
      recurrenceSpec: absoluteRule.encode(),
      reminderRules: rules,
      reminderMinutes: rules == null ? draft.reminderMinutes : null,
    );
    final nextSeries = root.copyWith(
      seriesRevisions: ChainRevisions.append(root, ordinal, nextTemplate),
    );
    final current = expectedOccurrence;
    final protected = current.chainTouched || _sessionRepository.readAll().any(
      (session) => session.planLink?.planId == current.id,
    );
    final nextCurrent = protected ? current : current.copyWith(
      chainTouched: true,
      at: start,
      title: nextTemplate.title,
      note: nextTemplate.note,
      quadrant: quadrant,
      deadline: due,
      deadlineHasTime: nextTemplate.deadlineHasTime,
      reminderRules: rules,
      reminderMinutes: rules == null ? current.reminderMinutes : null,
    );
    try {
      final applied = await repo.commitTransitions([
        CommittedPlanTransition(id: root.id, before: root, after: nextSeries),
        CommittedPlanTransition(id: current.id, before: current, after: nextCurrent),
      ]);
      if (applied) notifyListeners();
      return applied;
    } catch (_) {
      return false;
    }
  }
  /// Update one effective segment atomically without re-keying occurrences.
  /// Published exceptions (including task/focus history and tombstones) live
  /// on their original occurrence identities and are never rewritten here.
  Future<bool> saveFixedSeriesRevision({
    required PlanEntry expectedSeries,
    required DateTime effectiveFrom,
    required RecurrenceRule rule,
    required DateTime at,
    required String title,
    required String note,
    Quadrant? quadrant,
    required DateTime? deadline,
    required bool deadlineHasTime,
    List<PlanReminder>? reminderRules,
  }) async {
    final repo = _planRepository;
    final root = planSeriesById(expectedSeries.id);
    final from = _localDay(effectiveFrom);
    final start = at.toLocal();
    final due = deadline?.toLocal();
    final nextRules = reminderRules?.toSet().toList();
    if (repo is! SqlitePlanRepository ||
        root != expectedSeries ||
        root == null ||
        rule.frequency == RecurrenceFrequency.afterCompletion ||
        _fixedRule(root) == null ||
        !_fixedBetween(root, from, _nextDay(from)).iterator.moveNext() ||
        start.isBefore(from) ||
        title.trim().isEmpty ||
        RecurrenceEngine.validate(rule, start) != null ||
        (PlanEntry.dueMoment(due, deadlineHasTime)?.isBefore(start) ?? false)) {
      return false;
    }
    final old = _versionOn(root, from);
    if ((nextRules ?? old.effectiveReminderRules).any(
      (rule) => !rule.isValid ||
          (due == null && rule.basis == PlanReminderBasis.deadline),
    )) return false;
    final next = old.copyWith(
      at: start,
      title: title.trim(),
      note: note == old.note ? note : note.trim(),
      quadrant: quadrant,
      deadline: due,
      deadlineHasTime: due != null && deadlineHasTime,
      recurrenceSpec: rule.encode(),
      seriesRevisions: null,
      reminderRules: nextRules,
      reminderMinutes: nextRules == null ? old.reminderMinutes : null,
    );
    final updated = root.copyWith(
      seriesRevisions: SeriesRevisions.append(root, from, next),
    );
    final applied = await repo.commitTransitions([
      CommittedPlanTransition(id: root.id, before: root, after: updated),
    ]);
    if (applied) notifyListeners();
    return applied;
  }

  /// Snapshot-guarded editor update. Publish successful SQLite edits only
  /// after their transaction commits; rejected or failed writes keep the UI draft.
  Future<bool> savePlanEditCommitted({
    required PlanEntry expectedPlan,
    required bool editSeries,
    required String title,
    required DateTime at,
    required String note,
    Quadrant? quadrant,
    required PlanSchedule schedule,
    required DateTime? deadline,
    required bool deadlineHasTime,
    List<PlanReminder>? reminderRules,
    RecurrenceRule? recurrence,
  }) async {
    final id = expectedPlan.id;
    final current = editSeries ? planSeriesById(id) : planById(id);
    if (current == null || current != expectedPlan) return false;

    final repository = _planRepository;
    final staged = repository is SqlitePlanRepository ? <PlanEntry>[] : null;
    final valid = editSeries
        ? updatePlanSeries(
            id,
            title: title,
            at: at,
            note: note,
            quadrant: quadrant,
            deadline: deadline,
            deadlineHasTime: deadlineHasTime,
            reminderRules: reminderRules,
            recurrence: recurrence,
            staged: staged,
          )
        : updatePlan(
            id,
            title: title,
            at: at,
            note: note,
            quadrant: quadrant,
            schedule: current.isOccurrence ? null : schedule,
            deadline: current.isOccurrence ? _leaveDeadline : deadline,
            deadlineHasTime: current.isOccurrence ? null : deadlineHasTime,
            reminderRules: reminderRules,
            staged: staged,
          );
    if (!valid || staged == null || staged.isEmpty) return valid;
    if (repository is! SqlitePlanRepository) return false;
    try {
      final saved = await repository.commitTransitions([
        for (final entry in staged)
          CommittedPlanTransition(
            id: entry.id,
            before: repository.findById(entry.id),
            after: entry,
          ),
      ]);
      if (saved) notifyListeners();
      return saved;
    } catch (_) {
      return false;
    }
  }

  /// End a rule without deleting records or changing published identifiers.
  Future<bool> stopPlanSeries(String id, {DateTime? effectiveFrom}) =>
      _closeSeries(id, effectiveFrom: _localDay(effectiveFrom ?? today));

  /// Remove the template and unworked future instances from normal views.
  /// Recorded outcomes and plan-linked focus history remain resolvable.
  Future<bool> deletePlanSeriesPreservingHistory(String id) =>
      _closeSeries(id, archive: true);

  Future<bool> _closeSeries(
    String id, {
    DateTime? effectiveFrom,
    bool archive = false,
  }) async {
    final root = planSeriesById(id);
    final repo = _planRepository;
    if (root == null || repo is! SqlitePlanRepository) return false;
    if (root.seriesArchived) return archive;
    final oldStop = root.seriesStopsOn;
    if (!archive && oldStop != null && !effectiveFrom!.isBefore(oldStop)) {
      return true;
    }
    final linkedIds = {
      for (final session in _sessionRepository.readAll())
        if (session.planLink case final link?) link.planId,
    };
    final updates = <CommittedPlanTransition>[
      CommittedPlanTransition(
        id: root.id,
        before: root,
        after: root.copyWith(
          seriesStopsOn: archive ? root.day : effectiveFrom,
          seriesArchived: archive,
        ),
      ),
      for (final item in repo.readAll())
        if (item.seriesId == root.id &&
            item.status == PlanStatus.pending &&
            !item.isExcluded &&
            !linkedIds.contains(item.id) &&
            (archive || !item.occurrenceDay!.isBefore(effectiveFrom!)))
          CommittedPlanTransition(
            id: item.id,
            before: item,
            after: item.copyWith(suppressed: true),
          ),
    ];
    // Focus could be recorded against a projected, unmaterialized occurrence.
    // Keep that reference navigable after removing its virtual date.
    for (final linkedId in linkedIds) {
      final key = PlanEntry.parseOccurrenceId(linkedId);
      if (key?.seriesId != root.id || repo.findById(linkedId) != null) continue;
      final current = planById(linkedId);
      if (current != null &&
          (archive || !key!.day.isBefore(effectiveFrom!))) {
        updates.add(CommittedPlanTransition(
          id: current.id,
          before: null,
          after: current,
        ));
      }
    }
    try {
      final applied = await repo.commitTransitions(updates);
      if (applied) notifyListeners();
      return applied;
    } catch (_) {
      return false;
    }
  }
  bool deletePlan(String id) {
    final plan = planById(id);
    if (plan == null || plan.chainOrdinal != null || _isSeries(plan)) return false;
    if (plan.isOccurrence) {
      _writePlan(plan.copyWith(suppressed: true, status: PlanStatus.abandoned));
    } else if (!_planRepository.delete(id)) {
      return false;
    }
    notifyListeners();
    return true;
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
    await _goalSaveChain;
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

  /// Saves unparsed text verbatim; this path never creates a plan or reminder.
  Future<bool> saveRawIntakeToInbox(String raw) async {
    final repo = _noteRepository;
    if (raw.trim().isEmpty || repo is! SqliteNoteRepository) return false;
    await repo.insertCommitted(
      InboxNote(id: randomId('note'), content: raw, createdAt: DateTime.now()),
    );
    notifyListeners();
    return true;
  }

  InboxNote? noteById(String id) => _noteRepository.findById(id);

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
        createdAt: created,
      ),
      PlanEntry(
        id: 'p02',
        title: '晚上跑步 3 公里',
        at: at(today, 20, 0),
        createdAt: created.add(const Duration(minutes: 1)),
      ),
      PlanEntry(
        id: 'p03',
        title: '牙科复诊',
        at: at(tomorrow, 15, 0),
        note: '记得带医保卡',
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
