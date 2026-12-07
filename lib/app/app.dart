import 'dart:async';

import '../features/date_events/r2/date_event_repository.dart';
import '../features/search/r2/search_history_store.dart';
import '../features/reminders/r2/reminder_runner.dart';
import '../features/quick_record/r2/desktop_quick_record.dart';
import '../features/quick_record/r2/quick_record_editor.dart';
import '../features/quick_record/r2/quick_record_plan_session.dart';

import '../features/plans/presentation/widgets/desktop_plan_calendar.dart';
import '../features/settings/presentation/about_page.dart';
import '../features/settings/presentation/settings_page.dart';
import '../features/settings/presentation/webdav_sync_page.dart';
import '../features/statistics/presentation/statistics_page.dart';
import '../features/statistics/presentation/focus_history_page.dart';
import '../features/tasks/presentation/timer_groups_page.dart';
import 'navigation/desktop_app_control.dart';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/sync/http_webdav_transport.dart';
import '../data/sync/webdav_config.dart';
import '../data/sync/webdav_sync_service.dart';

import '../features/timer/application/surface_scope.dart';
import '../features/timer/application/timer_controller.dart';
import '../features/timer/application/timer_scope.dart';
import '../features/timer/application/timer_surface_sync.dart';
import '../features/timer/data/timer_state_store.dart';
import '../features/timer/domain/timer_mode.dart';
import '../features/timer/domain/timer_session_result.dart';
import '../features/timer/presentation/focus_timer_page.dart';
import '../features/timer/presentation/widgets/desktop_mini_frame.dart';
import '../shared/models/focus_session.dart';
import '../shared/widgets/desktop_caption_sync.dart';
import 'copy/app_copy.dart';
import 'branding/launcher_brand.dart';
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
    this.desktopControl,
    this.dateEvents,
    this.reminders,
    this.searchHistoryStore,
  });

  /// 由 `main()` 注入（已完成本地偏好读取）；测试中可为空，使用默认值。
  final CopyController? copyController;
  final ThemeController? themeController;
  final TimerController? timerController;

  /// 允许测试注入自定义数据，默认构建演示数据
  final AppState? appState;
  final DesktopAppControl? desktopControl;
  final R2DateEventRepository? dateEvents;
  final R2ReminderRunner? reminders;
  final SearchHistoryStore? searchHistoryStore;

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
  final _noticeMessengerKey = GlobalKey<ScaffoldMessengerState>();

  /// 外部要求切到哪个主页面
  final _noticeTarget = ValueNotifier<R2NoticeDestination?>(null);
  final ValueNotifier<AppDestination?> _destination =
      ValueNotifier<AppDestination?>(null);

  /// 全屏计时页是否已经打开：避免连点通知叠好几层
  bool _focusPageOpen = false;

  final ValueNotifier<DesktopCalendarRequest?> _calendarRequest = ValueNotifier(
    null,
  );
  Route<void>? _mcpRoute;
  bool _consentOpen = false;

  Future<bool> _openQuickRecordEditor(QuickRecordHandoff seed) async {
    final nav = _navigatorKey.currentState;
    if (!mounted || nav == null || nav.canPop() || _consentOpen) return false;
    return showQuickRecordEditor(nav.context, _appState, seed);
  }

  Object _navigateFromMcp(String page) {
    final nav = _navigatorKey.currentState;
    if (nav == null || _consentOpen) throw StateError('Window busy.');
    final current = _mcpRoute;
    if (page == 'back') {
      if (current?.isCurrent != true) throw StateError('No active MCP page.');
      nav.pop();
      return {'page': 'back'};
    }
    if (nav.canPop())
      throw StateError('Close the currently open page or editor first.');
    for (final destination in AppDestination.values) {
      if (destination.name == page) {
        _destination.value = destination;
        return {'page': page};
      }
    }
    final target = switch (page) {
      'settings' => const SettingsPage(),
      'statistics' => const StatisticsPage(),
      'focusHistory' => const FocusHistoryPage(),
      'timerGroups' => const TimerGroupsPage(),
      'syncSettings' => const WebDavSyncPage(),
      'about' => const AboutPage(),
      _ => throw StateError('Page unavailable.'),
    };
    final route = MaterialPageRoute<void>(builder: (_) => target);
    _mcpRoute = route;
    unawaited(
      nav.push(route).whenComplete(() {
        if (identical(_mcpRoute, route)) _mcpRoute = null;
      }),
    );
    return {'page': page};
  }

  Object _showCalendarFromMcp(DesktopCalendarRequest request) {
    _navigateFromMcp('plans');
    _calendarRequest.value = null;
    _calendarRequest.value = request;
    return {
      'view': request.view.name,
      'date': request.date.toIso8601String().split('T').first,
    };
  }

  Future<bool> _confirmFromMcp(String title, String message) async {
    final nav = _navigatorKey.currentState;
    if (!mounted || nav == null || _consentOpen || nav.canPop()) return false;
    _consentOpen = true;
    final route = DialogRoute<bool>(
      context: nav.context,
      barrierDismissible: true,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确认操作'),
          ),
        ],
      ),
    );
    final timer = Timer(const Duration(seconds: 22), () {
      if (route.isActive) nav.removeRoute(route, false);
    });
    try {
      return await nav.push(route) == true;
    } finally {
      timer.cancel();
      _consentOpen = false;
    }
  }

  Future<bool> _setMiniFromMcp(bool visible) async {
    final context = _navigatorKey.currentContext;
    if (context == null) return false;
    return DesktopMiniFrame.setVisible(context, visible);
  }

  /// 通知栏与桌面小组件的同步器（V1.0.0）
  late final TimerSurfaceSync _surfaces = TimerSurfaceSync(
    controller: _timerController,
    copyOf: () => _copyController.copy,
    todayMinutesOf: () => _appState.todayFocusMinutes,
    goalMinutesOf: () => _appState.focusGoalMinutes,
    plansOf: () => _appState.todayPlans,
    isDark: _isDark,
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
    if (!_autoSyncEnabled || !_appState.canSync || _syncService.isRunning)
      return;
    final DateTime now = DateTime.now();
    if (_suppressAutoSyncUntil != null && now.isBefore(_suppressAutoSyncUntil!))
      return;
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
    if (defaultTargetPlatform == TargetPlatform.windows) {
      DesktopQuickRecord.handoffEditor = _openQuickRecordEditor;
    }
    // 结束一次专注后写入内存统计（统计页立即可见）
    widget.reminders
      ?..onActivate = ((target) {
        _noticeTarget.value = null;
        _noticeTarget.value = target;
        if (target.source != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            final messenger = _noticeMessengerKey.currentState;
            if (messenger == null) return;
            messenger.showSnackBar(
              SnackBar(
                content: const Text('提醒已打开。'),
                action: SnackBarAction(
                  label: '10 分钟后提醒',
                  onPressed: () => unawaited(_snoozeNotice(target)),
                ),
              ),
            );
          });
        }
      })
      ..start();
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
      ..start();
    // 今日时长 / 目标变化时，小组件的概览也要跟着刷新
    _appState.addListener(_onAppStateChanged);
    widget.desktopControl
      ?..showConsent = _confirmFromMcp
      ..navigate = _navigateFromMcp
      ..showCalendar = _showCalendarFromMcp
      ..setMini = _setMiniFromMcp;
    _initializeAutoSync();
  }

  Future<void> _snoozeNotice(R2NoticeDestination target) async {
    final saved = await widget.reminders?.snooze(
      target,
      const Duration(minutes: 10),
    );
    if (!mounted) return;
    _noticeMessengerKey.currentState?.showSnackBar(
      SnackBar(content: Text(saved == true ? '将在 10 分钟后再次提醒。' : '提醒已失效或无法保存。')),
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
    final intervals = result.focusIntervals;
    final DateTime endedAt = intervals != null && intervals.isNotEmpty
        ? intervals.last.end
        : startedAt.add(Duration(seconds: result.seconds));
    final String title = (result.taskTitle ?? '').trim();
    _appState.recordSession(
      FocusSession(
        id: FocusSession.buildId(
          taskId: result.taskId,
          sessionStartedAt: startedAt,
          mode: result.mode,
        ),
        taskId: result.taskId,
        planLink: result.planLink,
        taskTitleSnapshot: title.isEmpty
            ? _copyController.copy.statsFocusUntitled
            : title,
        mode: result.mode,
        startedAt: startedAt,
        endedAt: endedAt,
        actualFocusSeconds: result.seconds,
        focusIntervals: intervals,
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
    if (DesktopQuickRecord.handoffEditor == _openQuickRecordEditor) {
      DesktopQuickRecord.handoffEditor = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    _appState.removeListener(_onAppStateChanged);
    _autoSyncTimer?.cancel();
    _surfaces.stop();
    widget.reminders?.stop();
    _noticeTarget.dispose();
    widget.desktopControl
      ?..showConsent = null
      ..navigate = null
      ..showCalendar = null
      ..setMini = null;
    _calendarRequest.dispose();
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
    final desktop = defaultTargetPlatform == TargetPlatform.windows;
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
                  child: MaterialApp(
                    title: desktop
                        ? LauncherBrand.forStyle(_copyController.style)
                              .launcherName
                        : _copyController.copy.appNameCn,
                    debugShowCheckedModeBanner: false,
                    navigatorKey: _navigatorKey,
                    scaffoldMessengerKey: _noticeMessengerKey,
                    locale: desktop ? const Locale('zh', 'CN') : null,
                    supportedLocales: desktop
                        ? const [Locale('zh', 'CN')]
                        : const [Locale('en', 'US')],
                    localizationsDelegates: desktop
                        ? GlobalMaterialLocalizations.delegates
                        : null,
                    // 主色跟着用户选的配色走，深浅两套由同一个种子生成
                    theme: AppTheme.build(
                      Brightness.light,
                      _themeController.seedColor,
                      desktop: desktop,
                    ),
                    darkTheme: AppTheme.build(
                      Brightness.dark,
                      _themeController.seedColor,
                      desktop: desktop,
                    ),
                    themeMode: _themeController.mode,
                    // 限制系统字体缩放范围，避免极端字号把布局撑坏
                    builder: (BuildContext context, Widget? child) {
                      final MediaQueryData mediaQuery = MediaQuery.of(context);
                      final frame = DesktopMiniFrame(
                        child: child ?? const SizedBox.shrink(),
                      );
                      return MediaQuery(
                        data: mediaQuery.copyWith(
                          textScaler:
                              (desktop
                                      ? TextScaler.linear(
                                          mediaQuery.textScaler.scale(16) /
                                              16 *
                                              1.07,
                                        )
                                      : mediaQuery.textScaler)
                                  .clamp(
                                    minScaleFactor: 0.9,
                                    maxScaleFactor: 1.25,
                                  ),
                        ),
                        child: desktop
                            ? DesktopCaptionSync(
                                playful:
                                    LauncherBrand.forStyle(
                                      _copyController.style,
                                    ) ==
                                    LauncherBrand.lazy,
                                brightness: switch (_themeController.mode) {
                                  ThemeMode.dark => Brightness.dark,
                                  ThemeMode.light => Brightness.light,
                                  ThemeMode.system =>
                                    mediaQuery.platformBrightness,
                                },
                                title:
                                    'FocusFlow',
                                child: frame,
                              )
                            : frame,
                      );
                    },
                    home: MainShell(
                      requested: _destination,
                      calendarRequest: _calendarRequest,
                      dateEvents: widget.dateEvents,
                      searchHistoryStore: widget.searchHistoryStore,
                      noticeTarget: _noticeTarget,
                      reminderRunner: widget.reminders,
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
