import '../../../app/copy/app_copy.dart';
import '../../../shared/models/plan_entry.dart';
import '../../../shared/utils/date_labels.dart';
import '../data/timer_surface_channel.dart';
import '../domain/pomodoro_phase.dart';
import '../domain/timer_mode.dart';
import '../domain/timer_state.dart';
import '../domain/timer_status.dart';
import 'timer_controller.dart';

/// 把计时状态搬到「应用之外」：通知栏与桌面小组件。
///
/// 两条硬规则：
/// 1. **这里不产生任何计时数据**：只读 [TimerController] 的状态，算的都是展示值；
///    暂停、继续、结束全部回传给控制器，结算口径仍然只有一套。
/// 2. **不做每秒推送**：通知与组件的数字由系统 Chronometer 自己走，
///    只有状态发生变化（开始 / 暂停 / 切阶段 / 换任务 / 结束）才推一次，
///    否则会变成每秒一次跨平台调用 + 重建通知。
class TimerSurfaceSync {
  TimerSurfaceSync({
    required this.controller,
    required this.copyOf,
    required this.todayMinutesOf,
    required this.goalMinutesOf,
    required this.plansOf,
    required this.isDark,
    this.channel = const TimerSurfaceChannel(),
  });

  final TimerController controller;

  final TimerSurfaceChannel channel;

  final AppCopy Function() copyOf;

  final int Function() todayMinutesOf;

  final int Function() goalMinutesOf;

  /// 今天的计划（含已完成标记），给「今日计划」组件用
  final List<PlanEntry> Function() plansOf;

  final bool Function() isDark;

  /// 用户点了通知 / 组件上的「打开」：由应用负责切到计时页
  void Function()? onOpenTimer;

  /// 用户点了「今日计划」组件：切到计划页
  void Function()? onOpenPlans;

  /// 第一次真正用到通知栏时，解释一次权限用途（由界面弹窗）
  void Function()? onPermissionPrompt;

  bool _started = false;
  String _lastSignature = '';
  bool _permissionChecked = false;
  bool _prompted = false;
  bool _nativeAvailable = false;

  /// 当前通知权限是否具备（设置页显示状态用）
  bool notificationsEnabled = false;

  void start() {
    if (_started) {
      return;
    }
    _started = true;
    controller.addListener(_onTimerChanged);
    channel.listen(
      onAction: _handleAction,
      onPermissionResult: (bool granted) {
        notificationsEnabled = granted;
        refresh();
      },
    );
    _consumePendingAction();
    _checkPermission();
    _push(force: true);
  }

  void stop() {
    if (!_started) {
      return;
    }
    _started = false;
    controller.removeListener(_onTimerChanged);
  }

  /// 数据变了（删除计时项、改目标、导入备份……）：组件上的今日数据要跟着变
  void refresh() => _push(force: true);

  Future<void> _consumePendingAction() async {
    final String? action = await channel.consumePendingAction();
    if (action != null && action.isNotEmpty) {
      _handleAction(action);
    }
  }

  Future<void> _checkPermission() async {
    if (_permissionChecked) {
      return;
    }
    _permissionChecked = true;
    _nativeAvailable = await channel.nativeAvailable();
    notificationsEnabled = _nativeAvailable &&
        await channel.notificationsEnabled();
  }

  /// 重新查询权限（从系统设置回来后调用）
  Future<void> refreshPermission() async {
    notificationsEnabled = await channel.notificationsEnabled();
    _permissionChecked = true;
    _push(force: true);
  }

  Future<bool> requestPermission() async {
    notificationsEnabled = await channel.requestPermission();
    _permissionChecked = true;
    return notificationsEnabled;
  }

  void _onTimerChanged() {
    _push();
    _maybePromptPermission();
  }

  /// 第一次开始计时时，解释一次为什么要通知权限。
  ///
  /// 不放在启动时：用户还没开始用计时，弹权限只会被随手拒掉。
  void _maybePromptPermission() {
    if (!_nativeAvailable || _prompted || !controller.status.isActive) {
      return;
    }
    _prompted = true;
    if (notificationsEnabled) {
      return;
    }
    onPermissionPrompt?.call();
  }

  void _handleAction(String action) {
    switch (action) {
      case 'pause':
        controller.pause();
      case 'resume':
        controller.resume();
      case 'finish':
        controller.finish();
      case 'openTimer':
        onOpenTimer?.call();
      case 'openPlans':
        onOpenPlans?.call();
    }
    _push(force: true);
  }

  // ---------------------------------------------------------------------------
  // 构建展示数据
  // ---------------------------------------------------------------------------

  void _push({bool force = false}) {
    final Map<String, Object?> widgetState = _buildWidgetState();
    final Map<String, Object?>? notificationState = _buildNotificationState();
    final String status = widgetState['status'].toString();
    final bool running = status == 'running';
    // 签名只放「变了才需要重画」的字段。
    // 运行中的走时数字（clockText / elapsedSeconds / remaining）由系统
    // Chronometer 自己推进，不进签名；否则计时器每跳一秒就会重建一次通知
    // 和桌面组件，既费电又会让通知栏一直闪。
    final String signature = <String>[
      status,
      widgetState['title'].toString(),
      widgetState['statusText'].toString(),
      if (!running) widgetState['clockText'].toString(),
      widgetState['todayValue'].toString(),
      widgetState['goalPercent'].toString(),
      widgetState['primaryLabel'].toString(),
      widgetState['dark'].toString(),
      // 计划变了（勾掉一项、改时间、导入备份）也要重画「今日计划」组件
      widgetState['plansCount'].toString(),
      widgetState['plansProgress'].toString(),
      widgetState['plansEmptyText'].toString(),
      widgetState['plansFooter'].toString(),
      widgetState['planTime1'].toString(),
      widgetState['planTime2'].toString(),
      widgetState['planTime3'].toString(),
      widgetState['planLine1'].toString(),
      widgetState['planLine2'].toString(),
      widgetState['planLine3'].toString(),
      notificationState == null
          ? 'none'
          : <String>[
              notificationState['status'].toString(),
              notificationState['title'].toString(),
              notificationState['text'].toString(),
              notificationState['bigText'].toString(),
              notificationState['countdown'].toString(),
              notificationState['pauseLabel'].toString(),
              notificationState['resumeLabel'].toString(),
              notificationState['finishLabel'].toString(),
            ].join('~'),
    ].join('|');
    if (!force && signature == _lastSignature) {
      return;
    }
    _lastSignature = signature;
    channel.pushWidget(widgetState);
    channel.pushNotification(notificationState);
  }

  bool get _hasActiveTimer => controller.status.isActive;

  bool get _isRunning => controller.status == TimerStatus.running;

  bool get _isCountdown {
    final TimerState state = controller.state;
    return state.mode != TimerMode.stopwatch && state.targetSeconds > 0;
  }

  /// 通知/组件上的那一行状态。
  ///
  /// 运行中的文案**不带跳秒的数字**：通知的时间由系统 Chronometer 自己走，
  /// 文本里再写一份「剩余 24:59」的话，一是不跟着走会变成假信息，二是会让
  /// 下面 `_push` 的签名每秒都变，变成每秒重建一次通知。
  /// 暂停时数字是冻住的，写进去没有这个问题。
  String _statusLine(AppCopy copy) {
    final TimerState state = controller.state;
    if (!state.status.isActive) {
      return '';
    }
    final int elapsed = state.elapsedSeconds(controller.clock.now());
    final int remaining = state.targetSeconds > 0
        ? (state.targetSeconds - elapsed).clamp(0, state.targetSeconds)
        : 0;
    if (state.status == TimerStatus.paused) {
      final String elapsedText = DateLabels.timerClock(elapsed);
      if (_isCountdown) {
        return '${copy.notifPaused(elapsedText)} · '
            '${copy.notifRemaining(DateLabels.clock(remaining))}';
      }
      return copy.notifPaused(elapsedText);
    }
    switch (state.mode) {
      case TimerMode.stopwatch:
        return copy.notifStopwatchRunning;
      case TimerMode.countdown:
        return copy.notifCountdownRunning;
      case TimerMode.pomodoro:
        if (state.phase == PomodoroPhase.work) {
          return copy.notifPomodoroRunning(state.completedWorkRounds + 1);
        }
        return copy.notifPomodoroBreak;
    }
  }

  String _title(AppCopy copy) {
    final String title = (controller.state.taskTitle ?? '').trim();
    return title.isEmpty ? copy.widgetFreeTask : title;
  }

  String? _groupLine(AppCopy copy) {
    if (controller.groupRunTotal <= 0) {
      return null;
    }
    return copy.notifGroupProgress(
      controller.groupRunPosition,
      controller.groupRunTotal,
      controller.groupRunTitle ?? '',
    );
  }

  Map<String, Object?>? _buildNotificationState() {
    if (!_hasActiveTimer) {
      return null;
    }
    final AppCopy copy = copyOf();
    final TimerState state = controller.state;
    final DateTime now = controller.clock.now();
    final int elapsed = state.elapsedSeconds(now);
    final int remaining = state.targetSeconds > 0
        ? (state.targetSeconds - elapsed).clamp(0, state.targetSeconds)
        : 0;
    final String line = _statusLine(copy);
    final String? group = _groupLine(copy);
    final bool running = state.status == TimerStatus.running;
    return <String, Object?>{
      'status': running ? 'running' : 'paused',
      'title': _title(copy),
      'text': line,
      'bigText': group == null ? line : '$line\n$group',
      // Chronometer 需要绝对时间：正计时给「起点」，倒计时给「终点」
      'startMs': running && !_isCountdown
          ? now.millisecondsSinceEpoch - elapsed * 1000
          : 0,
      'endMs': running && _isCountdown
          ? now.millisecondsSinceEpoch + remaining * 1000
          : 0,
      'countdown': _isCountdown,
      'elapsedSeconds': elapsed,
      'pauseLabel': copy.notifPauseAction,
      'resumeLabel': copy.notifResumeAction,
      'finishLabel': copy.notifFinishAction,
      'channelName': copy.notifChannelName,
      'channelDescription': copy.notifChannelDescription,
      'canPause': true,
    };
  }

  Map<String, Object?> _buildWidgetState() {
    final AppCopy copy = copyOf();
    final TimerState state = controller.state;
    final DateTime now = controller.clock.now();
    final int elapsed = state.elapsedSeconds(now);
    final int remaining = state.targetSeconds > 0
        ? (state.targetSeconds - elapsed).clamp(0, state.targetSeconds)
        : 0;
    final int today = todayMinutesOf();
    final int goal = goalMinutesOf();
    final int percent = goal <= 0
        ? 0
        : ((today / goal) * 100).clamp(0, 100).round();
    final bool active = _hasActiveTimer;
    final bool running = _isRunning;

    final String clockText = !active
        ? '00:00'
        : _isCountdown
        ? DateLabels.clock(remaining)
        : DateLabels.timerClock(elapsed);

    return <String, Object?>{
      'hasTimer': active,
      'status': !active
          ? 'idle'
          : running
          ? 'running'
          : 'paused',
      'title': active ? _title(copy) : copy.widgetIdleTitle,
      'statusText': active ? _statusLine(copy) : copy.widgetIdleStatus,
      'clockText': clockText,
      'countdown': _isCountdown,
      'startMs': running && !_isCountdown
          ? now.millisecondsSinceEpoch - elapsed * 1000
          : 0,
      'endMs': running && _isCountdown
          ? now.millisecondsSinceEpoch + remaining * 1000
          : 0,
      'primaryLabel': !active
          ? copy.widgetStart
          : running
          ? copy.notifPauseAction
          : copy.notifResumeAction,
      'openGlyph': '↗',
      'todayLabel': copy.widgetTodayLabel,
      'todayValue': DateLabels.duration(today),
      // 没设目标时别在组件上留一行空白，明确写出来
      'goalText': goal <= 0
          ? copy.widgetNoGoal
          : copy.widgetGoalLine(DateLabels.duration(goal), percent),
      'goalPercent': percent,
      'dark': isDark(),
      ..._planFields(copy),
    };
  }

  /// 「今日计划」组件的数据。
  ///
  /// 只列**还没做完**的：桌面上要知道的是「今天还剩什么」，把做过的再列一遍
  /// 没有意义，做完的只体现在右上角的 `2/5` 计数和那条细进度里。
  /// 时间和标题**分开送**：原生那边要把时间排成小列、标题单独省略号截断，
  /// 拼成一个字符串的话，长标题会把时间挤没。
  /// 三行放不下时，第三行换成「还有 N 项没做」，而不是悄悄截断。
  Map<String, Object?> _planFields(AppCopy copy) {
    final List<PlanEntry> plans = plansOf();
    final int total = plans.length;
    final int done = plans.where((PlanEntry plan) => plan.isDone).length;
    final List<PlanEntry> pending = plans
        .where((PlanEntry plan) => !plan.isDone)
        .toList()
      ..sort((PlanEntry a, PlanEntry b) => a.at.compareTo(b.at));

    final String count = '$done/$total';
    final int progress = total == 0 ? 0 : ((done / total) * 100).round();

    if (pending.isEmpty) {
      return <String, Object?>{
        'plansTitle': copy.widgetPlansTitle,
        'plansCount': count,
        'plansProgress': progress,
        // 一条都没有 和 全做完了 是两件事，文案不能混
        'plansEmptyText': total == 0
            ? copy.widgetPlansEmpty
            : copy.widgetPlansAllDone,
        'plansEmptyHint': total == 0
            ? copy.widgetPlansEmptyHint
            : copy.widgetPlansDoneHint,
      };
    }

    final Map<String, Object?> fields = <String, Object?>{
      'plansTitle': copy.widgetPlansTitle,
      'plansCount': count,
      'plansProgress': progress,
      'plansFooter': copy.widgetPlansFooter,
    };
    final List<PlanEntry> rows = pending.take(3).toList();
    for (int i = 0; i < rows.length; i++) {
      fields['planTime${i + 1}'] = DateLabels.time(rows[i].at);
      fields['planLine${i + 1}'] = rows[i].title;
    }
    if (pending.length > 3) {
      // 第三行改成汇总：它没有具体时间，原生那边会去掉圆点和时间列
      fields.remove('planTime3');
      fields['planLine3'] = copy.widgetPlansMore(pending.length - 2);
    }
    return fields;
  }
}
