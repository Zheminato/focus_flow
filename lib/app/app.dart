import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/sync/http_webdav_transport.dart';
import '../data/sync/webdav_config.dart';
import '../data/sync/webdav_sync_service.dart';

import '../features/notifications/in_app_notice.dart';
import '../features/notifications/plan_reminder_scheduler.dart';
import '../features/sync/application/sync_shortcut.dart';
import '../features/timer/application/surface_scope.dart';
import '../features/timer/application/timer_controller.dart';
import '../features/timer/application/timer_scope.dart';
import '../features/timer/application/timer_surface_sync.dart';
import '../features/timer/data/timer_state_store.dart';
import '../features/timer/domain/timer_mode.dart';
import '../features/timer/domain/timer_session_result.dart';
import '../features/timer/presentation/focus_timer_page.dart';
import '../shared/models/focus_session.dart';
import 'copy/app_copy.dart';
import 'copy/copy_provider.dart';
import 'navigation/app_destination.dart';
import 'navigation/main_shell.dart';
import 'state/app_scope.dart';
import 'state/app_state.dart';
import 'state/appearance_backup.dart';
import 'state/theme_controller.dart';
import 'theme/app_theme.dart';

/// FocusFlow 应用根组件。
///
/// 职责：
/// - 持有全局状态（[AppState]）、主题控制器（[ThemeController]）、
///   文案控制器（[CopyController]）与计时控制器（[TimerController]）；
/// - 注入 [AppScope] / [ThemeScope] / [CopyScope] / [TimerScope]，
///   让任意页面都能读取数据、切换主题与文案风格、操作同一个计时器；
/// - 监听应用生命周期：从后台回来时按真实时间校正计时。
class FocusFlowApp extends StatefulWidget {
  const FocusFlowApp({
    super.key,
    this.copyController,
    this.themeController,
    this.timerController,
    this.appState,
  });

  /// 由 `main()` 注入（已完成本地偏好读取）；测试中可为空，使用默认值。
  final CopyController? copyController;
  final ThemeController? themeController;
  final TimerController? timerController;

  /// 允许测试注入自定义数据，默认构建演示数据
  final AppState? appState;

  @override
  State<FocusFlowApp> createState() => _FocusFlowAppState();
}

class _FocusFlowAppState extends State<FocusFlowApp>
    with WidgetsBindingObserver {
  late final AppState _appState = widget.appState ?? AppState.demo();

  late final bool _ownsCopyController = widget.copyController == null;
  late final bool _ownsThemeController = widget.themeController == null;
  late final bool _ownsTimerController = widget.timerController == null;
  late final bool _ownsAppState = widget.appState == null;

  late final CopyController _copyController =
      widget.copyController ?? CopyController();
  late final ThemeController _themeController =
      widget.themeController ?? ThemeController();

  late final TimerController _timerController =
      widget.timerController ??
      TimerController(
        store: PrefsTimerStateStore(),
        onSessionFinished: _recordSession,
      );

  /// 点通知 / 小组件要跳转时用（MaterialApp 的 Navigator 句柄）
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  /// 外部要求切到哪个主页面
  final ValueNotifier<AppDestination?> _destination =
      ValueNotifier<AppDestination?>(null);

  /// 全屏计时页是否已经打开：避免连点通知叠好几层
  bool _focusPageOpen = false;

  /// 通知栏与桌面小组件的同步器（V1.0.0）
  late final TimerSurfaceSync _surfaces = TimerSurfaceSync(
    controller: _timerController,
    copyOf: () => _copyController.copy,
    todayMinutesOf: () => _appState.todayFocusMinutes,
    goalMinutesOf: () => _appState.focusGoalMinutes,
    plansOf: () => _appState.todayPlans,
    isDark: _isDark,
  );

  /// 应用内轻提示（计时结束 / 计划提醒）
  final NoticeCenter _notices = NoticeCenter();

  /// 计划提醒的系统闹钟排程
  late final PlanReminderScheduler _reminders = PlanReminderScheduler(
    _surfaces.channel,
  );

  late final WebDavSyncService _syncService = WebDavSyncService(
    state: _appState,
    configStore: WebDavConfigStore(),
    transportFactory: createHttpWebDavTransport,
    captureAppearance: AppearanceBackup.capture,
    applyAppearance: (Map<String, Object?> preferences) {
      AppearanceBackup.apply(preferences);
      _copyController.load();
      _themeController.load();
    },
  );

  /// 各页面工具栏上的同步按钮共用这一份状态：
  /// 没配置 WebDAV 时按钮不出现，点一下就跑现有的 [WebDavSyncService.sync]
  late final SyncShortcut _syncShortcut = SyncShortcut(
    WebDavConfigStore(),
    _syncService,
  );
  Timer? _autoSyncTimer;
  bool _autoSyncEnabled = false;
  DateTime? _suppressAutoSyncUntil;

  Future<void> _initializeAutoSync() async {
    final config = await WebDavConfigStore().load();
    _autoSyncEnabled =
        config.autoSync && config.isConfigured && _appState.canSync;
    if (_autoSyncEnabled) {
      await _syncService.initialize();
      await _runAutoSync();
    }
  }

  Future<void> _runAutoSync() async {
    if (!_autoSyncEnabled || !_appState.canSync || _syncService.isRunning) {
      return;
    }
    final DateTime now = DateTime.now();
    if (_suppressAutoSyncUntil != null &&
        now.isBefore(_suppressAutoSyncUntil!)) {
      return;
    }
    try {
      await _syncService.sync(allowFirstMerge: false);
    } catch (_) {
      // 自动同步失败不打断本地操作；设置页会显示具体原因。
    } finally {
      _suppressAutoSyncUntil = DateTime.now().add(const Duration(seconds: 10));
    }
  }

  void _scheduleAutoSync() {
    if (!_autoSyncEnabled) return;
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer(const Duration(seconds: 4), _runAutoSync);
  }

  bool _isDark() {
    if (_themeController.mode == ThemeMode.dark) {
      return true;
    }
    if (_themeController.mode == ThemeMode.light) {
      return false;
    }
    return WidgetsBinding.instance.platformDispatcher.platformBrightness ==
        Brightness.dark;
  }

  /// 通知权限只解释一次的标记
  static const String _notifExplainedKey = 'focus_flow.notif.explained';

  @override
  void initState() {
    super.initState();
    // 结束一次专注后写入内存统计（统计页立即可见）
    _timerController.onSessionFinished = _recordSession;
    // 启动时恢复的计时如果已经到点，补记这一次结果
    _timerController.deliverPendingSession();
    // 监听前后台切换：后台停掉刷新、回前台按时间戳补算
    WidgetsBinding.instance.addObserver(this);
    // 通知栏 / 小组件：启动时就同步一次（上次没跑完的计时会立刻回到通知栏）
    _surfaces
      ..onOpenTimer = _openTimerFromSurface
      ..onOpenPlans = _openPlansFromSurface
      ..onPermissionPrompt = _explainNotification
      ..onTimerEnded = _onTimerEndedNotice
      ..onPlanReminder = _onPlanReminderNotice
      ..start();
    // 计划提醒：把未来还没到点的提醒排进系统闹钟
    _appState.attachReminderScheduler(_reminders);
    _appState.loadReminderSettings();
    // 今日时长 / 目标变化时，小组件的概览也要跟着刷新
    _appState.addListener(_onAppStateChanged);
    _initializeAutoSync();
    // 同步按钮是否需要出现，取决于设置页里有没有配好 WebDAV
    _syncShortcut.load();
  }

  /// 系统闹钟到点：计时结束。
  ///
  /// 原生侧会主动震动 + 发基本通知，这里只在通知不可用时用应用内提示兜底。
  void _onTimerEndedNotice(Map<String, Object?> data) {
    if (_surfaces.notificationsEnabled) {
      return;
    }
    final String title = (data['title'] as String?)?.trim() ?? '';
    final String body = (data['text'] as String?)?.trim() ?? '';
    _notices.show(
      InAppNotice(
        title: title.isEmpty
            ? _copyController.copy.notifCountdownTitleFallback
            : title,
        body: body.isEmpty ? _copyController.copy.notifCountdownFinished : body,
        kind: NoticeKind.timerEnd,
        createdAt: DateTime.now(),
      ),
    );
  }

  /// 系统闹钟到点：计划提醒
  void _onPlanReminderNotice(Map<String, Object?> data) {
    final String title = (data['title'] as String?)?.trim() ?? '';
    final String body = (data['text'] as String?)?.trim() ?? '';
    _notices.show(
      InAppNotice(
        title: title.isEmpty ? _copyController.copy.planReminderDue : title,
        body: body,
        kind: NoticeKind.planReminder,
        planId: data['planId'] as String?,
        createdAt: DateTime.now(),
      ),
    );
  }

  void _onAppStateChanged() {
    _surfaces.refresh();
    _scheduleAutoSync();
  }

  /// 点通知或小组件「打开」：切到计时页；有活动计时就把全屏页推到最上面
  void _openTimerFromSurface() {
    _destination.value = AppDestination.tasks;
    if (!_timerController.status.isActive || _focusPageOpen) {
      return;
    }
    final NavigatorState? navigator = _navigatorKey.currentState;
    if (navigator == null) {
      return;
    }
    _focusPageOpen = true;
    navigator
        .push(
          MaterialPageRoute<void>(
            builder: (BuildContext context) => const FocusTimerPage(),
          ),
        )
        .whenComplete(() => _focusPageOpen = false);
  }

  /// 点「今日计划」组件：直接切到计划页
  void _openPlansFromSurface() {
    _destination.value = AppDestination.plans;
  }

  /// 第一次开始计时时解释一次通知权限（不放在启动时）
  ///
  /// 只问一次：用户选了「算了」之后再开计时、或者进程被回收后恢复计时，
  /// 都不该反复弹同一个框。想补授权走设置页的「系统设置」入口。
  Future<void> _explainNotification() async {
    // 自动化测试没有系统权限弹窗；生产与 Debug 真机仍按需解释。
    if (const bool.fromEnvironment('FLUTTER_TEST')) {
      return;
    }
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_notifExplainedKey) ?? false) {
      return;
    }
    final BuildContext? context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) {
      return;
    }
    final AppCopy copy = _copyController.copy;
    final bool? allow = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(copy.notifPermissionTitle),
        content: Text(copy.notifPermissionBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(copy.notifPermissionLater),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(copy.notifPermissionAllow),
          ),
        ],
      ),
    );
    // 问过就记下来（无论用户选哪个），下次开计时不再重复打扰
    await prefs.setBool(_notifExplainedKey, true);
    if (allow == true) {
      await _surfaces.requestPermission();
    }
  }

  /// 一次专注结束后写进专注历史。
  ///
  /// 记录 id 由「任务 + 会话开始时间 + 模式」确定性生成，所以即使系统
  /// 把进程杀掉、下次启动补记同一次结算，也不会在历史里多出一条。
  void _recordSession(TimerSessionResult result) {
    if (result.seconds <= 0) {
      return;
    }
    final DateTime startedAt =
        result.startedAt ??
        DateTime.now().subtract(Duration(seconds: result.seconds));
    final DateTime endedAt = startedAt.add(Duration(seconds: result.seconds));
    final String title = (result.taskTitle ?? '').trim();
    _appState.recordSession(
      FocusSession(
        id: FocusSession.buildId(
          taskId: result.taskId,
          sessionStartedAt: startedAt,
          mode: result.mode,
        ),
        taskId: result.taskId,
        taskTitleSnapshot: title.isEmpty
            ? _copyController.copy.statsFocusUntitled
            : title,
        mode: result.mode,
        startedAt: startedAt,
        endedAt: endedAt,
        actualFocusSeconds: result.seconds,
        targetSeconds: result.targetSeconds,
        completionReason: result.reason,
        pomodoroCompletedRounds: result.mode == TimerMode.pomodoro
            ? result.completedRounds
            : 0,
        groupId: result.groupId,
        createdAt: DateTime.now(),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _timerController.sync();
        _runAutoSync();
        // 用户可能刚在设置页配好 / 清掉了 WebDAV，回到前台再读一次
        _syncShortcut.load();
      case AppLifecycleState.paused:
        _timerController.handleAppPaused();
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _appState.removeListener(_onAppStateChanged);
    _autoSyncTimer?.cancel();
    _surfaces.stop();
    _destination.dispose();
    // 只销毁自己创建的实例：注入进来的由调用方负责（测试里各自清理）
    if (_ownsAppState) {
      _appState.dispose();
    }
    if (_ownsCopyController) {
      _copyController.dispose();
    }
    if (_ownsThemeController) {
      _themeController.dispose();
    }
    if (_ownsTimerController) {
      _timerController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      // 主题与文案任一变化都重建一次根节点，保证全站同步
      listenable: Listenable.merge(<Listenable>[
        _themeController,
        _copyController,
      ]),
      builder: (BuildContext context, Widget? child) {
        return AppScope(
          state: _appState,
          child: ThemeScope(
            controller: _themeController,
            child: CopyScope(
              controller: _copyController,
              child: TimerScope(
                controller: _timerController,
                child: SurfaceScope(
                  sync: _surfaces,
                  child: SyncScope(
                    shortcut: _syncShortcut,
                    child: MaterialApp(
                      title: _copyController.copy.appNameCn,
                      debugShowCheckedModeBanner: false,
                      navigatorKey: _navigatorKey,
                      // 主色跟着用户选的配色走，深浅两套由同一个种子生成
                      theme: AppTheme.build(
                        Brightness.light,
                        _themeController.seedColor,
                      ),
                      darkTheme: AppTheme.build(
                        Brightness.dark,
                        _themeController.seedColor,
                      ),
                      themeMode: _themeController.mode,
                      // 限制系统字体缩放范围，避免极端字号把布局撑坏
                      builder: (BuildContext context, Widget? child) {
                        final MediaQueryData mediaQuery = MediaQuery.of(
                          context,
                        );
                        return MediaQuery(
                          data: mediaQuery.copyWith(
                            textScaler: mediaQuery.textScaler.clamp(
                              minScaleFactor: 0.9,
                              maxScaleFactor: 1.25,
                            ),
                          ),
                          // 应用内轻提示盖在整个导航栈之上：
                          // 计时结束与计划提醒在前台时由它呈现，
                          // 后台由主动震动 + 通知栏基本通知呈现，
                          // 两者不会同时出现
                          child: InAppNoticeHost(
                            center: _notices,
                            onTap: (InAppNotice notice) {
                              if (notice.kind == NoticeKind.planReminder) {
                                _destination.value = AppDestination.plans;
                              } else {
                                _openTimerFromSurface();
                              }
                            },
                            child: child ?? const SizedBox.shrink(),
                          ),
                        );
                      },
                      home: MainShell(requested: _destination),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
