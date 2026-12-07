import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../shared/models/focus_session.dart';
import '../../../shared/models/task_item.dart';
import '../../../shared/models/task_timer_config.dart';
import '../../../shared/utils/clock.dart';
import '../data/timer_state_store.dart';
import '../../../shared/models/plan_focus_link.dart';
import '../domain/pomodoro_phase.dart';
import '../r2/focus_activity_ledger.dart';
import '../domain/timer_mode.dart';
import '../domain/timer_session_result.dart';
import '../domain/timer_state.dart';
import '../domain/timer_status.dart';

/// 全应用唯一的计时器控制器。
///
/// 三种模式共用这一个实例，同一时刻只有一个活动计时，因此不会出现
/// 「两个计时器同时跑、时间互相覆盖」的问题。
///
/// 精度原则：
/// - 真实经过多久由 [TimerState.elapsedSeconds] 用时间戳现算，
///   `Timer.periodic` 只负责让界面每秒重绘一次，**不参与计时**；
/// - 暂停时把当前区间结算进累计秒数并清空起点，继续时重新记起点；
/// - 结束时用 `completionHandled` 去重，倒计时归零、番茄钟工作阶段只结算一次。
class TimerController extends ChangeNotifier {
  TimerController({
    this.clock = const SystemClock(),
    this.store,
    this.onSessionFinished,
    TimerState? initialState,
  }) : _state = initialState ?? TimerState.initial(),
       _lastCountdownMinutes = _legacyCountdownPreset(initialState);

  /// 自定义倒计时：下限 1 分钟
  static const int minCountdownMinutes = 1;

  /// 自定义倒计时：上限 24 小时
  static const int maxCountdownMinutes = 24 * 60;

  /// 默认倒计时时长（分钟）
  static const int defaultCountdownMinutes = 25;

  /// 短于这个秒数的一次「结束」不写入专注历史。
  ///
  /// 误触开始又立刻结束不应该在统计里变成一次专注；番茄钟的一个工作阶段
  /// 本身就长于这个值，所以不会误伤。
  static const int minSessionSeconds = 60;

  /// 和活动计时状态一起落盘的「计时集运行快照」字段名。
  ///
  /// 存在同一份 JSON 里，就不会出现「计时恢复了、队列没恢复」的半截状态。
  static const String groupRunKey = 'groupRun';

  /// 时间来源（测试可注入假时钟）
  final Clock clock;

  /// 活动计时状态的存储（为空表示不持久化，便于单元测试）
  final TimerStateStore? store;

  /// 一次专注结束后的回调（由 `app.dart` 接到 AppState 上）
  ///
  /// 之所以不是 final：控制器需要在 `main()` 里先恢复状态，
  /// 那时还拿不到 AppState，回调是随后才装上的。
  void Function(TimerSessionResult result)? onSessionFinished;

  TimerState _state;
  Timer? _ticker;
  Future<void> _saveChain = Future<void>.value();
  bool _disposed = false;
  bool _restoreFailed = false;
  int _lastCountdownMinutes;

  /// 当前这次会话使用的配置快照。
  ///
  /// 开始计时时从待办配置复制一份，之后即使待办被编辑也不会影响这次运行——
  /// 这是「不能在执行中改变正在进行的计时参数」的实现方式。
  TaskTimerConfig _config = const TaskTimerConfig();

  /// 当前会话的配置快照（只读）
  TaskTimerConfig get config => _config;

  /// 本次番茄钟的轮数上限，0 表示不限（首页手动切到番茄钟时就是这种「一直循环」）
  ///
  /// 之所以和配置快照分开：`TaskTimerConfig` 是给待办用的，默认目标是 1 轮；
  /// 而首页单独用番茄钟时不希望做一轮就被判定「流程结束」。两者语义不同，
  /// 混在一个字段里会让老行为悄悄改变。
  int _targetFocusRounds = 0;

  /// 恢复时已经到点、但回调还没装上的结果（可能不止一条：崩溃恢复 + 补记）
  final List<TimerSessionResult> _pendingSessions = <TimerSessionResult>[];

  /// 正在连续执行的计时集（为空表示当前不是由计时集驱动的）
  ///
  /// 存的是开始那一刻的成员快照，之后在编辑器里改顺序 / 删项都不会影响
  /// 正在跑的这一次。队列跟着活动计时状态一起落盘，重启后接回原来的位置。
  _GroupQueue? _group;

  // ---------------------------------------------------------------------------
  // 读取
  // ---------------------------------------------------------------------------

  TimerState get state => _state;

  TimerMode get mode => _state.mode;

  TimerStatus get status => _state.status;

  /// 界面要显示的秒数（正计时为已过去，其余为剩余）
  int get displaySeconds => _state.displaySeconds(clock.now());

  /// 当前阶段已走的比例（0~1），正计时没有目标时返回 0
  double get progress {
    final int target = _state.targetSeconds;
    if (target <= 0) {
      return 0;
    }
    return (_state.elapsedSeconds(clock.now()) / target).clamp(0.0, 1.0);
  }

  /// 上次启动时的状态无法恢复（数据损坏），界面可以提示一次
  bool get restoreFailed => _restoreFailed;

  /// 计时进行中是否允许切换模式 / 改时长 / 换任务
  bool get isLocked => _state.status.isActive;

  /// 当前是否在跑一个计时集
  bool get hasGroupRun => _group != null;

  /// 当前在跑的计时集 id（没有在跑时为 null）
  String? get groupRunId => _group?.id;

  /// 正在执行的计时集名称
  String? get groupRunTitle => _group?.title;

  /// 当前是第几项（从 1 开始；没有在跑时为 0）
  int get groupRunPosition => _group == null ? 0 : _group!.index + 1;

  /// 这一组一共几项
  int get groupRunTotal => _group?.tasks.length ?? 0;

  /// 当前这项在组里的计时项 id
  String? get groupRunTaskId {
    final _GroupQueue? run = _group;
    if (run == null || run.index >= run.tasks.length) {
      return null;
    }
    return run.tasks[run.index].id;
  }

  /// 当前倒计时选中的分钟数
  int get countdownMinutes => _lastCountdownMinutes;

  /// 番茄钟接下来该进哪个休息阶段
  PomodoroPhase get nextBreakPhase => _breakAfter(_state.completedWorkRounds);

  /// 本任务的番茄钟是否已经做满设定的轮数
  ///
  /// 为 true 时不再安排休息：这是「达到专注轮数后结束该任务的番茄钟流程」的判定点。
  bool get isPomodoroCycleDone =>
      _state.mode == TimerMode.pomodoro &&
      _targetFocusRounds > 0 &&
      _state.completedWorkRounds >= _targetFocusRounds;

  /// 某个阶段的时长（秒），来自本次会话的配置快照
  int _phaseSeconds(PomodoroPhase phase) {
    return switch (phase) {
      PomodoroPhase.work => _config.focusMinutes * 60,
      PomodoroPhase.shortBreak => _config.shortBreakMinutes * 60,
      PomodoroPhase.longBreak => _config.longBreakMinutes * 60,
    };
  }

  /// 第 [completedRounds] 轮之后该长休息还是短休息
  PomodoroPhase _breakAfter(int completedRounds) {
    if (completedRounds > 0 &&
        completedRounds % _config.longBreakInterval == 0) {
      return PomodoroPhase.longBreak;
    }
    return PomodoroPhase.shortBreak;
  }

  // ---------------------------------------------------------------------------
  // 恢复
  // ---------------------------------------------------------------------------

  /// 启动时调用：读取上次保存的活动计时并按真实时间校正。
  ///
  /// 恢复后会立刻检查「是否已经到点」——应用在后台放了一小时，
  /// 重新打开时应该直接看到完成状态，而不是从暂停的地方接着走。
  Future<void> restore() async {
    final TimerStateStore? activeStore = store;
    if (activeStore == null) {
      return;
    }
    final Map<String, Object?>? data = await activeStore.read();
    if (data == null) {
      return;
    }
    final TimerState? restored = TimerState.fromJson(data);
    if (restored == null) {
      // 数据不可用：回到空闲，清掉坏数据，不让应用带着半截状态运行
      _restoreFailed = true;
      await activeStore.clear();
      _safeNotify();
      return;
    }
    _state = restored;
    final bool alreadySettled =
        restored.status == TimerStatus.finished &&
        restored.completionHandled &&
        restored.resultSeconds != null;
    // 队列必须在 _normalize 之前恢复：后台期间到点时会立刻接下一项，
    // 那时若队列还是空的，这一组就断了。
    _group = _GroupQueue.fromJson(data[groupRunKey]);
    if (_state.status == TimerStatus.idle) {
      // 空闲状态不可能还挂着一个运行中的组（数据来自半个写操作或旧版本）
      _group = null;
    }
    _restoreConfiguration(data);
    _normalize(restored: true);
    if (alreadySettled &&
        _state.status == TimerStatus.finished &&
        (_state.mode != TimerMode.pomodoro || !_state.phase.isBreak)) {
      // 结算已经落盘、但记录可能还没写进库（进程在这中间被杀）：
      // 这里补发一次，记录 id 是确定性的，重复提交不会多出一条。
      //
      // 但 V0.4.0 落盘的活动计时没有 `sessionStart` 字段，旧的番茄钟也可能
      // 从没记过起点。这时 id 里的时间只能靠「现在倒推」，每次启动都会算出
      // 一个新的 id，于是同一次专注被重复记成好几条。所以先回填一个起点并
      // 随 `_persist()` 一起落盘，之后的启动就都用同一个值了。
      final int settledSeconds = _state.resultSeconds!;
      if (_state.sessionStartedAt == null) {
        _state = _state.copyWith(
          sessionStartedAt: clock.now().subtract(
            Duration(seconds: settledSeconds),
          ),
        );
      }
      _emitSession(
        settledSeconds,
        reason: _inferredFinishedReason(settledSeconds),
        focusIntervals: _state.focusIntervals,
        sessionStartedAt: _state.sessionStartedAt,
      );
    }
    if (_state.status == TimerStatus.finished && _group != null) {
      // 崩溃发生在「结算已落盘、接下一项还没落盘」之间时，
      // 这里补一次推进，避免界面停在已完成却还显示「正在跑」。
      // 但恢复出来的下一项只摆好、不自动开跑。
      _advanceGroup(autoStart: false);
    }
    _ensureTicker();
    _persist();
  }

  /// 系统时间被改动时，起点可能落在「未来」，会让计时倒着走，这里拉回当前时间
  void _clampFutureStart(DateTime now) {
    final DateTime? start = _state.startedAt;
    if (start != null && start.isAfter(now)) {
      _state = _state.copyWith(startedAt: now, focusIntervals: null);
    }
  }

  /// 按真实时间校正状态：处理「后台期间已经到点」和「已结束但没有结果」两种情况
  void _normalize({required bool restored}) {
    final DateTime now = clock.now();
    _clampFutureStart(now);

    if (_state.status == TimerStatus.running &&
        !_state.completionHandled &&
        _state.isExpired(now)) {
      _complete(now, notify: false);
      return;
    }

    if (_state.status == TimerStatus.finished && _state.resultSeconds == null) {
      _state = _state.copyWith(
        resultSeconds: _state.elapsedSeconds(now),
        accumulatedSeconds: _state.elapsedSeconds(now),
        startedAt: null,
        completionHandled: true,
      );
    }

    if (restored) {
      _safeNotify();
    }
  }

  // ---------------------------------------------------------------------------
  // 生命周期
  // ---------------------------------------------------------------------------

  /// 从后台回到前台：重新按时间戳校正，必要时补结算
  void sync() {
    _normalize(restored: false);
    _ensureTicker();
    _safeNotify();
  }

  /// 退到后台：停掉刷新用的 ticker，把状态落盘
  ///
  /// 停 ticker 只是省电，时间本身由时间戳推算，回来时补算即可。
  void handleAppPaused() {
    _stopTicker();
    _persist();
  }

  // ---------------------------------------------------------------------------
  // 操作：通用的开始 / 暂停 / 继续 / 结束 / 重置
  // ---------------------------------------------------------------------------

  /// 开始（已完成状态下再次调用等于「再来一轮」）
  void start({bool retainPlan = false}) {
    if (_state.status == TimerStatus.running) {
      return;
    }
    if (_state.status == TimerStatus.paused) {
      resume();
      return;
    }
    // 番茄钟的「工作完成」状态下不能直接开始，必须经过休息或重置
    if (_state.mode == TimerMode.pomodoro &&
        _state.status == TimerStatus.finished) {
      return;
    }

    final DateTime now = clock.now();
    final clearPreviousPlan =
        _state.status == TimerStatus.finished && !retainPlan && _group == null;
    _state = _state.copyWith(
      planLink: clearPreviousPlan ? null : _state.planLink,
      status: TimerStatus.running,
      targetSeconds: _targetFor(_state.mode, _state.phase),
      accumulatedSeconds: 0,
      startedAt: now,
      completionHandled: false,
      resultSeconds: null,
      focusIntervals: const <FocusActivityInterval>[],
      // 这一段专注从此刻开始：历史记录的归属日期按这个时间算
      sessionStartedAt: now,
    );
    _ensureTicker();
    _persist();
    _safeNotify();
  }

  /// 暂停：把已经跑过的这一段时间结算进累计秒数
  void pause() {
    if (_state.status != TimerStatus.running) {
      return;
    }
    final DateTime now = clock.now();
    final int elapsed = _state.elapsedSeconds(now);
    if (_state.mode != TimerMode.stopwatch &&
        _state.targetSeconds > 0 &&
        elapsed >= _state.targetSeconds) {
      // 正好卡在到点这一刻，直接按完成处理，别停在 00:00 的暂停态
      _complete(now);
      return;
    }
    _state = _state.copyWith(
      status: TimerStatus.paused,
      accumulatedSeconds: elapsed,
      startedAt: null,
      focusIntervals: _closedFocusIntervals(elapsed),
    );
    _stopTicker();
    _persist();
    _safeNotify();
  }

  /// 继续：换一个新的起点，从累计时间接着算
  void resume() {
    if (_state.status != TimerStatus.paused) {
      return;
    }
    final DateTime now = clock.now();
    final previous = _state.focusIntervals;
    final overlapsPrior =
        previous != null &&
        previous.isNotEmpty &&
        now.isBefore(previous.last.end);
    _state = _state.copyWith(
      status: TimerStatus.running,
      startedAt: now,
      focusIntervals: overlapsPrior ? null : previous,
    );
    _ensureTicker();
    _persist();
    _safeNotify();
  }

  /// 结束本次并记录结果（正计时 / 倒计时使用）
  ///
  /// 番茄钟不走这里：中途结束就是「放弃本轮」，由 [reset] 处理，不计入轮数。
  void finish() {
    if (!_state.status.isActive) {
      return;
    }
    if (_state.mode == TimerMode.pomodoro) {
      reset();
      return;
    }
    final DateTime now = clock.now();
    final int elapsed = _state.elapsedSeconds(now);
    if (elapsed <= 0) {
      // 一秒都没走，结束等同于重置
      reset();
      return;
    }
    _state = _state.copyWith(
      status: TimerStatus.finished,
      accumulatedSeconds: elapsed,
      startedAt: null,
      completionHandled: true,
      resultSeconds: elapsed,
      focusIntervals: _closedFocusIntervals(elapsed),
    );
    _stopTicker();
    _persist();
    _safeNotify();
    _emitSession(
      elapsed,
      reason: FocusEndReason.earlyStop,
      sessionStartedAt: _state.sessionStartedAt,
      focusIntervals: _state.focusIntervals,
    );
    // 正计时靠「结束本次」算跑完，这里也要接下一项
    _advanceGroup();
  }

  /// 重置当前这一轮：回到初始值，不记录、不增加轮数
  ///
  /// 番茄钟在休息阶段重置时回到工作阶段（放弃这段休息），
  /// 已完成轮数保留，长休息的节奏不会被这一次重置打乱。
  ///
  /// 有计时集在跑时重置等同于「放弃这一组」：不会自动接下一项。
  void reset() {
    final DateTime now = clock.now();
    // 重置前先把「已经投入的时间」取出来：番茄钟中途放弃也要如实记一笔
    final int invested = _state.elapsedSeconds(now);
    final bool abandonedWork =
        _state.mode == TimerMode.pomodoro &&
        _state.phase == PomodoroPhase.work &&
        _state.status.isActive;
    final DateTime? sessionStart = _state.sessionStartedAt;
    final intervalsBeforeReset = _closedFocusIntervals(invested);
    final int target = _state.targetSeconds;
    final String? groupId = _group?.id;
    final planBeforeReset = _state.planLink;

    _stopTicker();
    _group = null;
    final bool isPomodoro = _state.mode == TimerMode.pomodoro;
    final PomodoroPhase phase = isPomodoro ? PomodoroPhase.work : _state.phase;
    _state = _state.copyWith(
      status: TimerStatus.idle,
      phase: phase,
      targetSeconds: _targetFor(_state.mode, phase),
      accumulatedSeconds: 0,
      startedAt: null,
      completionHandled: false,
      resultSeconds: null,
      sessionStartedAt: null,
      planLink: null,
    );
    _persist();
    _safeNotify();
    if (abandonedWork && invested >= minSessionSeconds) {
      _emitSession(
        invested,
        reason: FocusEndReason.abandoned,
        targetSeconds: target,
        focusIntervals: intervalsBeforeReset,
        sessionStartedAt: sessionStart,
        groupId: groupId,
        planLink: planBeforeReset,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // 模式 / 时长
  // ---------------------------------------------------------------------------

  /// 切换模式。计时进行中不允许切换，返回 false 由调用方提示。
  bool selectMode(TimerMode mode) {
    if (mode == _state.mode) {
      return true;
    }
    if (_state.status.isActive) {
      return false;
    }
    // 手动切模式意味着「不按某个待办的目标轮数走」，回到不限轮数
    _targetFocusRounds = 0;
    _stopTicker();
    _state = _state.copyWith(
      mode: mode,
      status: TimerStatus.idle,
      phase: mode == TimerMode.pomodoro ? _state.phase : PomodoroPhase.work,
      targetSeconds: _targetFor(mode, _state.phase),
      accumulatedSeconds: 0,
      startedAt: null,
      completionHandled: false,
      resultSeconds: null,
    );
    _persist();
    _safeNotify();
    return true;
  }

  /// 设置倒计时时长（分钟）。非法值返回 false，由调用方给出提示。

  /// Change the target of only the active countdown or Pomodoro phase.
  /// The clock anchor, elapsed work, and configuration for future runs do not change.
  bool canAdjustActiveDuration(int deltaMinutes) =>
      _adjustedActiveTarget(deltaMinutes, clock.now()) != null;

  bool adjustActiveDuration(int deltaMinutes) {
    final updated = _adjustedActiveTarget(deltaMinutes, clock.now());
    if (updated == null) return false;
    _state = _state.copyWith(targetSeconds: updated);
    _persist();
    _safeNotify();
    return true;
  }

  int? _adjustedActiveTarget(int deltaMinutes, DateTime now) {
    if (_disposed ||
        (deltaMinutes != -5 &&
            deltaMinutes != -1 &&
            deltaMinutes != 1 &&
            deltaMinutes != 5) ||
        !_state.status.isActive ||
        _state.mode == TimerMode.stopwatch ||
        _state.completionHandled ||
        _state.targetSeconds <= 0 ||
        _state.isExpired(now)) {
      return null;
    }
    final target = _state.targetSeconds + deltaMinutes * 60;
    return target > _state.elapsedSeconds(now) &&
            target <= TimerState.maxTargetSeconds
        ? target
        : null;
  }

  bool setCountdownMinutes(int minutes) {
    if (minutes < minCountdownMinutes || minutes > maxCountdownMinutes) {
      return false;
    }
    if (_state.status.isActive) {
      return false;
    }
    _lastCountdownMinutes = minutes;
    if (_state.mode != TimerMode.countdown) {
      return true;
    }
    _state = _state.copyWith(
      status: TimerStatus.idle,
      targetSeconds: minutes * 60,
      accumulatedSeconds: 0,
      startedAt: null,
      completionHandled: false,
      resultSeconds: null,
    );
    _persist();
    _safeNotify();
    return true;
  }

  // ---------------------------------------------------------------------------
  // 番茄钟阶段推进
  // ---------------------------------------------------------------------------

  /// 工作阶段结束后，由用户确认进入休息（不自动开始）
  ///
  /// 做满本任务设定的轮数后不再进入休息，由界面提示流程结束。
  void startBreak() {
    if (_state.mode != TimerMode.pomodoro ||
        _state.status != TimerStatus.finished ||
        _state.phase != PomodoroPhase.work ||
        isPomodoroCycleDone) {
      return;
    }
    _enterPhase(nextBreakPhase, status: TimerStatus.running);
  }

  /// 休息结束后由用户回到工作阶段；默认先准备，明确点击开始可直接运行。
  void startNextRound({bool autoStart = false}) {
    if (_state.mode != TimerMode.pomodoro ||
        _state.status != TimerStatus.finished ||
        !_state.phase.isBreak) {
      return;
    }
    _enterPhase(
      PomodoroPhase.work,
      status: autoStart ? TimerStatus.running : TimerStatus.idle,
    );
  }

  /// 重置整个番茄钟循环：轮数清零，回到工作阶段
  void resetPomodoroCycle() {
    _stopTicker();
    _state = _state.copyWith(
      phase: PomodoroPhase.work,
      status: TimerStatus.idle,
      targetSeconds: _phaseSeconds(PomodoroPhase.work),
      accumulatedSeconds: 0,
      startedAt: null,
      completedWorkRounds: 0,
      completionHandled: false,
      resultSeconds: null,
    );
    _persist();
    _safeNotify();
  }

  /// Start a new cycle; only the explicit plan continuation retains its link.
  void restartPomodoroCycle({bool retainPlan = false}) {
    if (_state.mode != TimerMode.pomodoro ||
        !isPomodoroCycleDone ||
        _state.status != TimerStatus.finished)
      return;
    _state = _state.copyWith(
      completedWorkRounds: 0,
      planLink: retainPlan || _group != null ? _state.planLink : null,
    );
    _enterPhase(PomodoroPhase.work, status: TimerStatus.running);
  }

  void _enterPhase(PomodoroPhase phase, {required TimerStatus status}) {
    _stopTicker();
    _state = _state.copyWith(
      phase: phase,
      status: status,
      targetSeconds: _phaseSeconds(phase),
      accumulatedSeconds: 0,
      startedAt: status == TimerStatus.running ? clock.now() : null,
      completionHandled: false,
      resultSeconds: null,
      focusIntervals: const <FocusActivityInterval>[],
      // 休息阶段不产生专注记录；工作阶段从这一刻重新起算
      sessionStartedAt:
          status == TimerStatus.running && phase == PomodoroPhase.work
          ? clock.now()
          : null,
    );
    if (status == TimerStatus.running) {
      _ensureTicker();
    }
    _persist();
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // 关联待办
  // ---------------------------------------------------------------------------

  /// 按待办保存的配置直接开始一次专注。
  ///
  /// 这是「待办卡片点开始」的唯一入口：
  /// 1. 把配置复制成快照（之后改待办不影响这次运行）；
  /// 2. 按快照设置模式与目标时长；
  /// 3. 绑定任务，然后开始。
  ///
  /// 计时进行中调用会返回 false，由调用方提示「先结束当前这次」。
  ///
  /// [autoStart] 为 false 时只把这一项摆好、停在「准备开始」：进程被杀后
  /// 恢复出来的下一项不能自己跑起来，否则用户不在场也会凭空攒出专注时长。
  bool startForTask(
    TaskItem task,
    TaskTimerConfig config, {
    bool autoStart = true,
  }) => _startConfigured(
    config,
    task: task,
    planLink: _group != null ? _state.planLink : null,
    autoStart: autoStart,
  );

  /// Start an independent session, not a hidden copy of a selected task.
  bool startFree(TaskTimerConfig config, {bool autoStart = true}) {
    if (_state.status.isActive) return false;
    _group = null;
    return _startConfigured(config, autoStart: autoStart);
  }

  bool startForPlan(PlanFocusLink plan, TaskTimerConfig config) {
    if (_state.status.isActive) return false;
    _group = null;
    return _startConfigured(config, planLink: plan);
  }

  bool _startConfigured(
    TaskTimerConfig config, {
    TaskItem? task,
    PlanFocusLink? planLink,
    bool autoStart = true,
  }) {
    if (_state.status.isActive) {
      return false;
    }
    final TaskTimerConfig next = config.normalized();
    _config = next;
    // 记下这次的倒计时分钟，切换模式时 _targetFor 会用到
    if (!setCountdownMinutes(next.countdownMinutes)) {
      return false;
    }
    if (!selectMode(next.mode)) {
      return false;
    }
    // 轮数上限放在切换模式之后设置：selectMode 会把它清成「不限」
    _targetFocusRounds = next.targetFocusRounds;
    // 模式相同 / 上一次残留的阶段都会走到这里，统一重置成干净的一轮
    _state = _state.copyWith(
      status: TimerStatus.idle,
      phase: PomodoroPhase.work,
      targetSeconds: _targetFor(next.mode, PomodoroPhase.work),
      accumulatedSeconds: 0,
      startedAt: null,
      completionHandled: false,
      resultSeconds: null,
      completedWorkRounds: 0,
      taskId: task?.id,
      taskTitle: task?.title,
      planLink: planLink,
    );
    if (autoStart) {
      start();
    } else {
      _persist();
      _safeNotify();
    }
    return true;
  }

  /// 关联 / 取消关联当前待办。计时进行中不允许更改，避免一段专注算到两个任务头上。
  bool attachTask(String? id, String? title) {
    if (_state.status.isActive) {
      return false;
    }
    _state = _state.copyWith(taskId: id, taskTitle: title);
    _persist();
    _safeNotify();
    return true;
  }

  /// 关联的待办被删除：只解除关联，不影响正在进行的计时
  void onTaskDeleted(String id) {
    if (_state.taskId != id) {
      return;
    }
    _state = _state.copyWith(taskId: null, taskTitle: null);
    _persist();
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // 计时集：按顺序连续执行
  // ---------------------------------------------------------------------------

  /// 开始一个计时集：从第一项开始，跑完自动接上下一项。
  ///
  /// 传进来的是这一组的成员快照，之后在编辑器里改顺序不会影响正在跑的这一次。
  /// 计时进行中调用返回 false，由界面提示「先结束当前这次」。
  bool startGroup({
    required String id,
    required String title,
    required List<TaskItem> tasks,
    PlanFocusLink? planLink,
  }) {
    if (_state.status.isActive || tasks.isEmpty) {
      return false;
    }
    final _GroupQueue run = _GroupQueue(id: id, title: title, tasks: tasks);
    _group = run;
    final TaskItem first = run.tasks.first;
    if (!_startConfigured(first.timerConfig, task: first, planLink: planLink)) {
      _group = null;
      return false;
    }
    _safeNotify();
    return true;
  }

  /// 退出当前计时集（计时本身不动，只是不再自动接下一项）
  void stopGroup() {
    if (_group == null) {
      return;
    }
    _group = null;
    _persist();
    _safeNotify();
  }

  /// 当前这一项是否「已经跑完，可以接下一项」
  ///
  /// 番茄钟按轮数算：中途的阶段切换（工作 → 休息）不能算完成，
  /// 否则一组里配了 4 轮的番茄钟会只做 1 轮就被跳过。
  bool get _isCurrentGroupItemDone {
    if (_state.status != TimerStatus.finished) {
      return false;
    }
    if (_state.mode == TimerMode.pomodoro) {
      return _state.phase == PomodoroPhase.work && isPomodoroCycleDone;
    }
    return true;
  }

  /// 跑完一项后接上下一项；整组跑完就清空队列
  void _advanceGroup({bool autoStart = true}) {
    final _GroupQueue? run = _group;
    if (run == null || !_isCurrentGroupItemDone) {
      return;
    }
    final int next = run.index + 1;
    if (next >= run.tasks.length) {
      _group = null;
      _persist();
      _safeNotify();
      return;
    }
    run.index = next;
    final TaskItem task = run.tasks[next];
    if (!startForTask(task, task.timerConfig, autoStart: autoStart)) {
      // 起不来（理论上不会发生）就结束整组，避免卡在一个跑不动的队列上
      _group = null;
      _persist();
      _safeNotify();
    }
    // 成功启动时 startForTask 内部已经把新队列一起落盘
  }

  // ---------------------------------------------------------------------------
  // 内部实现
  // ---------------------------------------------------------------------------

  List<FocusActivityInterval>? _closedFocusIntervals(int settledSeconds) {
    final prior = _state.focusIntervals;
    if (prior == null ||
        (_state.mode == TimerMode.pomodoro && _state.phase.isBreak)) {
      return null;
    }
    final start = _state.startedAt;
    final delta = settledSeconds - _state.accumulatedSeconds;
    if (delta < 0) return null;
    if (_state.status != TimerStatus.running || delta == 0) return prior;
    if (start == null || (prior.isNotEmpty && start.isBefore(prior.last.end))) {
      return null;
    }
    return List<FocusActivityInterval>.unmodifiable([
      ...prior,
      FocusActivityInterval(start, start.add(Duration(seconds: delta))),
    ]);
  }

  /// 到点结算：写完成状态、增轮数、发结果，全部只做一次
  void _complete(DateTime now, {bool notify = true}) {
    if (_state.completionHandled) {
      return;
    }
    final bool isPomodoroWork =
        _state.mode == TimerMode.pomodoro && _state.phase == PomodoroPhase.work;
    final int result = _state.mode == TimerMode.stopwatch
        ? _state.elapsedSeconds(now)
        : _state.targetSeconds;

    _state = _state.copyWith(
      status: TimerStatus.finished,
      accumulatedSeconds: _state.mode == TimerMode.stopwatch
          ? _state.elapsedSeconds(now)
          : _state.targetSeconds,
      startedAt: null,
      completionHandled: true,
      completedWorkRounds: isPomodoroWork
          ? _state.completedWorkRounds + 1
          : _state.completedWorkRounds,
      resultSeconds: result,
      focusIntervals: _closedFocusIntervals(result),
    );
    _stopTicker();
    _persist();
    if (notify) {
      _safeNotify();
    }
    if (_state.mode != TimerMode.pomodoro || isPomodoroWork) {
      _emitSession(
        result,
        reason: FocusEndReason.targetReached,
        sessionStartedAt: _state.sessionStartedAt,
        focusIntervals: _state.focusIntervals,
      );
    }
    // 计时集：这一项跑完了，接上下一项
    _advanceGroup();
  }

  /// 结算一次专注，交给上层落库。
  ///
  /// [seconds] 是**实际专注秒数**：暂停、休息都不算在内。
  /// 太短（< [minSessionSeconds]）的一次结束不记录，避免误触污染统计。
  void _emitSession(
    int seconds, {
    required FocusEndReason reason,
    int? targetSeconds,
    DateTime? sessionStartedAt,
    String? groupId,
    PlanFocusLink? planLink,
    List<FocusActivityInterval>? focusIntervals,
  }) {
    if (seconds <= 0 || seconds < minSessionSeconds) {
      return;
    }
    final DateTime started =
        sessionStartedAt ??
        _state.sessionStartedAt ??
        clock.now().subtract(Duration(seconds: seconds));
    final TimerSessionResult result = TimerSessionResult(
      mode: _state.mode,
      seconds: seconds,
      phase: _state.phase,
      completedRounds: _state.completedWorkRounds,
      taskId: _state.taskId,
      taskTitle: _state.taskTitle,
      planLink: planLink ?? _state.planLink,
      startedAt: started,
      targetSeconds: targetSeconds ?? _state.targetSeconds,
      reason: reason,
      groupId: groupId ?? _group?.id,
      focusIntervals: focusIntervals,
    );
    final void Function(TimerSessionResult)? callback = onSessionFinished;
    if (callback == null) {
      // 恢复阶段还没装上回调（main 里恢复、initState 才接 AppState），先存着
      _pendingSessions.add(result);
      return;
    }
    callback(result);
  }

  /// 把恢复阶段暂存的结果交给回调（`app.dart` 装上回调后调用一次）
  void deliverPendingSession() {
    final void Function(TimerSessionResult)? callback = onSessionFinished;
    if (_pendingSessions.isEmpty || callback == null) {
      return;
    }
    final List<TimerSessionResult> pending = List<TimerSessionResult>.of(
      _pendingSessions,
    );
    _pendingSessions.clear();
    for (final TimerSessionResult result in pending) {
      callback(result);
    }
  }

  /// 从已完成状态反推结束原因（只在崩溃恢复补记时使用）。
  ///
  /// 反推出来的值不会覆盖已有记录：记录 id 是确定性的，库里已经有了就忽略。
  FocusEndReason _inferredFinishedReason(int seconds) {
    if (_state.mode == TimerMode.stopwatch) {
      return FocusEndReason.earlyStop;
    }
    if (_state.mode == TimerMode.pomodoro) {
      return _state.phase == PomodoroPhase.work
          ? FocusEndReason.targetReached
          : FocusEndReason.earlyStop;
    }
    return _state.targetSeconds > 0 && seconds >= _state.targetSeconds
        ? FocusEndReason.targetReached
        : FocusEndReason.earlyStop;
  }

  int _targetFor(TimerMode mode, PomodoroPhase phase) {
    return switch (mode) {
      TimerMode.stopwatch => 0,
      TimerMode.countdown => countdownMinutes * 60,
      TimerMode.pomodoro => _phaseSeconds(phase),
    };
  }

  void _ensureTicker() {
    if (_disposed || _state.status != TimerStatus.running) {
      return;
    }
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  /// ticker 只负责「到点结算」和「通知界面重绘」，不负责累加时间
  void _onTick() {
    if (_disposed) {
      return;
    }
    if (_state.status != TimerStatus.running) {
      _stopTicker();
      return;
    }
    final DateTime now = clock.now();
    _clampFutureStart(now);
    if (!_state.completionHandled && _state.isExpired(now)) {
      _complete(now);
      return;
    }
    _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// 串行落盘：多次操作按顺序写入，不会因为并发覆盖成旧状态

  static const _sessionConfigKey = 'activeTimerConfig';
  static const _presetCountdownKey = 'presetCountdownMinutes';
  static const _presetRoundsKey = 'presetFocusRounds';

  Map<String, Object?> _timerSnapshot(TimerState state) => {
    ...state.toJson(),
    groupRunKey: _group?.toJson(),
    _sessionConfigKey: _config.toJson(),
    _presetCountdownKey: _lastCountdownMinutes,
    _presetRoundsKey: _targetFocusRounds,
  };

  void _restoreConfiguration(Map<String, Object?> saved) {
    final raw = saved[_sessionConfigKey];
    // Old rows have no configuration. A saved group can still supply its
    // current task configuration; standalone legacy behavior is unchanged.
    final run = _group;
    final savedGroupTask = run == null ? null : run.tasks[run.index];
    final fallback = savedGroupTask?.id == _state.taskId
        ? (savedGroupTask?.timerConfig ?? const TaskTimerConfig())
        : const TaskTimerConfig();
    _config = raw is Map && raw['mode'] is String
        ? TaskTimerConfig.fromJson(raw)
        : fallback;
    final preset = saved[_presetCountdownKey];
    _lastCountdownMinutes =
        preset is int &&
            preset >= minCountdownMinutes &&
            preset <= maxCountdownMinutes
        ? preset
        : _legacyCountdownPreset(_state);
    final rounds = saved[_presetRoundsKey];
    _targetFocusRounds =
        rounds is int &&
            rounds >= 0 &&
            rounds <= TaskTimerConfig.maxTargetFocusRounds
        ? rounds
        : 0;
  }

  static int _legacyCountdownPreset(TimerState? state) {
    if (state != null &&
        state.mode == TimerMode.countdown &&
        state.targetSeconds > 0) {
      final minutes = (state.targetSeconds / 60).round();
      if (minutes >= minCountdownMinutes && minutes <= maxCountdownMinutes)
        return minutes;
    }
    return defaultCountdownMinutes;
  }

  void _persist() {
    final TimerStateStore? activeStore = store;
    if (activeStore == null) {
      return;
    }
    final Map<String, Object?> data = _timerSnapshot(_state);
    _saveChain = _saveChain.then((_) async {
      try {
        await activeStore.write(data);
      } catch (_) {
        // 写失败不影响当前计时
      }
    });
  }

  /// 导出备份用：把当前这次计时冻结成「暂停」，连同计时集进度一起返回。
  ///
  /// 没有正在进行 / 暂停中的计时时返回 null（空闲与已结束都不值得备份）。
  /// 冻结而不是原样导出，是为了不让「running + 半小时前的起点」跑到别的
  /// 设备上把中间那段空白时间也算成专注。
  Map<String, Object?>? exportPausedSnapshot() {
    if (!_state.status.isActive) {
      return null;
    }
    final DateTime now = clock.now();
    final seconds = _state.elapsedSeconds(now);
    return _timerSnapshot(
      _state.copyWith(
        status: TimerStatus.paused,
        accumulatedSeconds: seconds,
        focusIntervals: _closedFocusIntervals(seconds),
        startedAt: null,
      ),
    );
  }

  /// 导入备份后把活动计时恢复成备份里的样子（备份里恒为暂停态）。
  ///
  /// 先停掉本机正在跑的这一次，再整体换成备份的状态；解析不出来就当没有。
  void restoreFromSnapshot(Map<String, Object?>? snapshot) {
    _ticker?.cancel();
    _ticker = null;
    _group = null;
    if (snapshot == null) {
      _state = TimerState.initial();
      _persist();
      _safeNotify();
      return;
    }
    final TimerState? restored = TimerState.fromJson(snapshot);
    if (restored == null) {
      _state = TimerState.initial();
      _persist();
      _safeNotify();
      return;
    }
    // 备份里的计时统一按暂停态落地：不自动接着跑，由用户决定要不要继续
    _state = restored.status == TimerStatus.finished
        ? restored
        : restored.copyWith(status: TimerStatus.paused, startedAt: null);
    _group = _GroupQueue.fromJson(snapshot[groupRunKey]);
    _restoreConfiguration(snapshot);
    if (_state.status == TimerStatus.idle) {
      _group = null;
    }
    _persist();
    _safeNotify();
  }

  /// 等待所有落盘任务完成（测试与退出前使用）
  Future<void> flush() => _saveChain;

  @override
  void dispose() {
    _disposed = true;
    _stopTicker();
    super.dispose();
  }
}

/// 一次计时集运行的快照：成员、顺序、跑到第几项。
///
/// 跟着活动计时状态一起落盘，重启后能接回原来的位置；组本身的编辑
/// 不影响这次运行，因为这里存的是开始那一刻复制出来的成员。
class _GroupQueue {
  _GroupQueue({
    required this.id,
    required this.title,
    required this.tasks,
    this.index = 0,
  });

  final String id;
  final String title;

  /// 这一组的成员快照，顺序即执行顺序
  final List<TaskItem> tasks;

  /// 当前跑到第几项（0 起）
  int index;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'title': title,
    'index': index,
    'tasks': tasks
        .map((TaskItem task) => task.toJson())
        .toList(growable: false),
  };

  /// 任一项数据损坏就整组丢弃：宁可回到「没有在跑计时集」，
  /// 也不要恢复出一个顺序错乱、点开始就崩的队列。
  static _GroupQueue? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final Object? id = json['id'];
    final Object? title = json['title'];
    final Object? rawTasks = json['tasks'];
    if (id is! String || id.isEmpty || title is! String || rawTasks is! List) {
      return null;
    }
    final List<TaskItem> tasks = <TaskItem>[];
    for (final Object? raw in rawTasks) {
      final TaskItem? task = TaskItem.fromJson(raw);
      if (task == null) {
        return null;
      }
      tasks.add(task);
    }
    if (tasks.isEmpty) {
      return null;
    }
    final Object? rawIndex = json['index'];
    final int index = rawIndex is int ? rawIndex : 0;
    return _GroupQueue(
      id: id,
      title: title,
      tasks: tasks,
      index: index.clamp(0, tasks.length - 1).toInt(),
    );
  }
}
