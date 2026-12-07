import '../branding/launcher_brand.dart';

import '../../features/reminders/r2/reminder_runner.dart';
import '../../features/reminders/r2/notice_history_button.dart';
import '../../features/reminders/r2/notice_projection.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../features/date_events/r2/date_event_repository.dart';
import '../../features/date_events/r2/date_events_page.dart';
import '../../features/plans/presentation/widgets/planner_interactions.dart';
import '../../features/search/r2/app_search.dart';
import '../../features/search/r2/search_index.dart';
import '../../features/search/r2/search_history_store.dart';
import '../../features/search/r2/search_overlay.dart';
import '../../features/tasks/presentation/timer_group_editor_page.dart';
import '../../features/tasks/presentation/widgets/task_editor_sheet.dart';
import '../../shared/models/plan_entry.dart';
import '../../shared/utils/feedback.dart';
import '../state/app_scope.dart';

import '../../features/plans/presentation/widgets/desktop_plan_calendar.dart';

import 'package:material_ui/material_ui.dart';

import '../../features/home/presentation/home_page.dart';
import '../../features/inbox/presentation/inbox_page.dart';
import '../../features/plans/presentation/plans_page.dart';
import '../../features/quadrants/presentation/quadrants_page.dart';
import '../../features/tasks/presentation/tasks_page.dart';
import '../../features/settings/presentation/settings_page.dart';
import '../copy/copy_provider.dart';
import '../../shared/widgets/brand_mark.dart';
import '../theme/app_palette.dart';
import '../theme/app_theme.dart';
import 'app_destination.dart';
import 'floating_nav_bar.dart';

/// 应用外壳：五个主页面（首页 / 计划 / 四象限 / 收集箱 / 计时）+ 悬浮底部导航。
///
/// 统计不在底栏：它属于低频页面，入口在首页右上角的小圆钮里。
///
/// 使用 [FadeIndexedStack] 承载页面，保证切换时页面状态（滚动位置、选中日期、
/// 输入内容等）不丢失，同时带一个很轻的淡入过渡。
class MainShell extends StatefulWidget {
  const MainShell({
    super.key,
    this.requested,
    this.calendarRequest,
    this.dateEvents,
    this.noticeTarget,
    this.reminderRunner,
    this.searchHistoryStore,
  });

  final R2DateEventRepository? dateEvents;
  final SearchHistoryStore? searchHistoryStore;
  final ValueListenable<R2NoticeDestination?>? noticeTarget;
  final R2ReminderRunner? reminderRunner;

  final ValueListenable<DesktopCalendarRequest?>? calendarRequest;

  /// 外部（点通知、点小组件）要求切到某个主页面。
  ///
  /// 用 [ValueNotifier] 而不是全局单例：谁想跳转就把值放进来，外壳消费完
  /// 立刻清空，重复值不会把用户又拽回去一次。
  final ValueNotifier<AppDestination?>? requested;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = AppDestination.home.index;
  bool _searchOpen = false;
  int _dateOpenRequest = 0;
  final _dateRequests = ValueNotifier<({String id, int request})?>(null);
  final _history = SearchHistory();
  int get _dateIndex => AppDestination.values.length;

  Future<void> _showSearch() async {
    if (_searchOpen) return;
    setState(() => _searchOpen = true);
    final state = AppScope.of(context);
    try {
      final events = await widget.dateEvents?.list(archived: null) ?? const [];
      if (!mounted) return;

      final historyStore = widget.searchHistoryStore;
      var history = _history;
      if (historyStore != null) {
        try {
          history = await historyStore.load();
        } catch (_) {
          // Search remains useful when optional recent history can't load.
        }
      }
      if (!mounted) return;
      final documents = snapshotFocusFlowSearchDocuments(
        state,
        dateEvents: events,
      );
      final result = documents.length < searchIndexWorkerThreshold
          ? await showFocusFlowSearch(context, SearchIndex(documents), history)
          : await showLoadingFocusFlowSearch(
              context,
              prepareLargeSearchIndex(documents),
              history,
            );
      if (!mounted || result == null) return;
      _history.record(result);
      if (historyStore != null) {
        try {
          await historyStore.save(history);
        } catch (_) {
          // Never prevent opening a result because optional history failed.
        }
      }
      if (!mounted) return;
      switch (result.source) {
        case SearchSource.plan:
          final p = state.planById(result.id);
          if (p == null) break;
          _select(AppDestination.plans.index);
          final req = widget.calendarRequest;
          if (req is ValueNotifier<DesktopCalendarRequest?>) {
            req.value = (
              view: DesktopCalendarView.agenda,
              date: p.at.toLocal(),
            );
          }
          await PlannerInteractions(context).openEditor(
            p.at.toLocal(),
            plan: p,
            editSeries: p.schedule == PlanSchedule.daily && !p.isOccurrence,
          );
        case SearchSource.inbox:
          final note = state.noteById(result.id);
          if (note == null) break;
          _select(AppDestination.inbox.index);
          await showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('收集箱记录'),
              content: SingleChildScrollView(
                child: SelectableText(note.content),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('关闭'),
                ),
              ],
            ),
          );
        case SearchSource.timerTemplate:
          final task = state.taskById(result.id);
          if (task == null) break;
          _select(AppDestination.tasks.index);
          await showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            builder: (_) => TaskEditorSheet(
              initialTask: task,
              onSubmit: (edit) => state.updateTask(
                task.id,
                title: edit.title,
                timerConfig: edit.timerConfig,
              ),
            ),
          );
        case SearchSource.timerGroup:
          final group = state.timerGroupById(result.id);
          if (group == null) break;
          _select(AppDestination.tasks.index);
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => TimerGroupEditorPage(group: group),
            ),
          );
        case SearchSource.dateEvent:
          _select(_dateIndex);
          _dateRequests.value = (id: result.id, request: ++_dateOpenRequest);
      }
    } catch (_) {
      if (mounted) showAppToast(context, '暂时无法搜索本地记录，请重试。');
    } finally {
      if (mounted) setState(() => _searchOpen = false);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.requested?.addListener(_onRequested);
    widget.noticeTarget?.addListener(_openNotice);
  }

  @override
  void didUpdateWidget(covariant MainShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.noticeTarget != widget.noticeTarget) {
      oldWidget.noticeTarget?.removeListener(_openNotice);
      widget.noticeTarget?.addListener(_openNotice);
    }
    if (oldWidget.requested != widget.requested) {
      oldWidget.requested?.removeListener(_onRequested);
      widget.requested?.addListener(_onRequested);
    }
  }

  @override
  void dispose() {
    widget.requested?.removeListener(_onRequested);
    widget.noticeTarget?.removeListener(_openNotice);
    _dateRequests.dispose();
    super.dispose();
  }

  void _openNotice() {
    final target = widget.noticeTarget?.value;
    if (!mounted || target == null) return;
    _navigateNotice(target);
  }

  Future<void> _navigateNotice(R2NoticeDestination target) async {
    if (Navigator.of(context).canPop()) {
      showAppToast(context, '先保留或关闭当前编辑，再打开提醒对应记录。');
      return;
    }
    if (target.kind == R2NoticeKind.dateEvent) {
      try {
        final event = await widget.dateEvents?.get(target.id);
        if (!mounted) return;
        if (event == null) {
          showAppToast(context, '原倒数日已删除，提醒记录仍可查看。');
          return;
        }
      } catch (_) {
        if (mounted) showAppToast(context, '暂无法读取原倒数日，请重试。');
        return;
      }
      // The existing date event request switches to the archived list if needed.
      _select(_dateIndex);
      _dateRequests.value = (id: target.id, request: ++_dateOpenRequest);
      return;
    }
    final plan = AppScope.of(context).planById(target.id);
    if (plan == null) {
      showAppToast(context, '原项目已删除或归档，提醒记录仍可查看。');
      return;
    }
    _select(AppDestination.plans.index);
    final req = widget.calendarRequest;
    if (req is ValueNotifier<DesktopCalendarRequest?>) {
      req.value = (view: DesktopCalendarView.agenda, date: plan.at.toLocal());
    }
    PlannerInteractions(context).openEditor(plan.at, plan: plan);
  }

  void _onRequested() {
    final AppDestination? destination = widget.requested?.value;
    if (destination == null) {
      return;
    }
    widget.requested!.value = null;
    if (!mounted || destination.index == _currentIndex) {
      return;
    }
    setState(() => _currentIndex = destination.index);
  }

  void _select(int index) {
    if (index == _currentIndex) {
      return;
    }
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size screen = MediaQuery.sizeOf(context);
        // 用最短边识别平板，避免 852×393 的手机横屏被误判为平板。
        final bool tablet = screen.shortestSide >= 700;
        final bool wide = constraints.maxWidth >= 1024;
        final bool windows =
            Theme.of(context).platform == TargetPlatform.windows;
        final Widget content = MainShellScope(
          onSelect: _select,
          child: _PhoneBody(
            index: _currentIndex,
            calendarRequest: widget.calendarRequest,
            dateEvents: windows ? widget.dateEvents : null,
            dateRequests: _dateRequests,
            onSelected: _select,
            showBottomNav: !tablet && !windows,
            // 平板上键盘弹出时不让内容区跟着缩：五个页面都在 IndexedStack 里，
            // 每帧按新的高度重排一遍就是输入法动画掉帧的来源。
            resizeToAvoidBottomInset: !tablet && !windows,
          ),
        );
        if (!tablet && !windows) return content;
        return Scaffold(
          // 侧栏是定高的 Column，body 一缩就会溢出，桌面上那条黄黑条纹就是它。
          // 内容区自己也不用跟着缩（页面里的输入框都在顶部或弹层里）。
          resizeToAvoidBottomInset: false,
          body: Row(
            children: <Widget>[
              if (windows)
                _DesktopTabletSidebar(
                  index: _currentIndex,
                  onSelected: _select,
                  compact:
                      constraints.maxWidth <
                      R2DesktopMetrics.navCompactBreakpoint,
                  onDateEvents: widget.dateEvents == null
                      ? null
                      : () => _select(_dateIndex),
                  dateEventsSelected: _currentIndex == _dateIndex,
                )
              else if (wide)
                _ExpandedSidebar(index: _currentIndex, onSelected: _select)
              else
                NavigationRail(
                  selectedIndex: _currentIndex,
                  onDestinationSelected: _select,
                  labelType: NavigationRailLabelType.none,
                  leading: const SizedBox(height: 12),
                  trailing: IconButton(
                    tooltip: CopyScope.of(context).settingsTitle,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (BuildContext context) => const SettingsPage(),
                      ),
                    ),
                    icon: const Icon(Icons.settings_outlined),
                  ),
                  destinations: <NavigationRailDestination>[
                    for (final AppDestination d in AppDestination.values)
                      NavigationRailDestination(
                        icon: Icon(d.icon),
                        selectedIcon: Icon(d.activeIcon),
                        label: Text(CopyScope.of(context).navLabel(d)),
                      ),
                  ],
                ),
              const VerticalDivider(width: 1),
              Expanded(
                child: windows && widget.dateEvents != null
                    ? CallbackShortcuts(
                        bindings: {
                          const SingleActivator(
                            LogicalKeyboardKey.keyF,
                            control: true,
                          ): _showSearch,
                          const SingleActivator(
                            LogicalKeyboardKey.keyN,
                            control: true,
                          ): () {
                            final day = AppScope.of(context).today;
                            PlannerInteractions(context).openEditor(day);
                          },
                        },
                        child: Focus(
                          autofocus: true,
                          child: Column(
                            children: [
                              SizedBox(
                                height: R2DesktopMetrics.searchStripHeight,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    if (widget.reminderRunner
                                        case final runner?)
                                      R2NoticeHistoryButton(
                                        runner: runner,
                                        onOpen: _navigateNotice,
                                      ),
                                    IconButton(
                                      key: const ValueKey('r2-search-button'),
                                      tooltip: '搜索 (Ctrl+F)',
                                      icon: const Icon(
                                        Icons.search_rounded,
                                        size: 19,
                                      ),
                                      onPressed: _searchOpen
                                          ? null
                                          : _showSearch,
                                    ),
                                    const SizedBox(width: 12),
                                  ],
                                ),
                              ),
                              const Divider(height: 1),
                              Expanded(child: content),
                            ],
                          ),
                        ),
                      )
                    : content,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 手机与内容区共用的页面栈；平板只把底部导航换成侧栏，不重建页面。
class _PhoneBody extends StatelessWidget {
  const _PhoneBody({
    required this.index,
    required this.onSelected,
    required this.showBottomNav,
    this.resizeToAvoidBottomInset = true,
    this.calendarRequest,
    this.dateEvents,
    this.dateRequests,
  });

  final R2DateEventRepository? dateEvents;
  final ValueListenable<({String id, int request})?>? dateRequests;
  final int index;
  final ValueChanged<int> onSelected;
  final bool showBottomNav;
  final bool resizeToAvoidBottomInset;
  final ValueListenable<DesktopCalendarRequest?>? calendarRequest;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return Scaffold(
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: FadeIndexedStack(
              index: index,
              children: <Widget>[
                const HomePage(),
                PlansPage(calendarRequest: calendarRequest),
                const QuadrantsPage(),
                const InboxPage(),
                const TasksPage(),
                if (dateEvents case final repository?)
                  R2DateEventsPage(
                    repository: repository,
                    targetRequests: dateRequests,
                  ),
              ],
            ),
          ),
          if (showBottomNav)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      height: 34,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[
                            palette.background.withValues(alpha: 0),
                            palette.background,
                          ],
                        ),
                      ),
                    ),
                    Container(
                      height: MediaQuery.viewPaddingOf(context).bottom + 78,
                      color: palette.background,
                    ),
                  ],
                ),
              ),
            ),
          if (showBottomNav)
            Positioned(
              left: 16,
              right: 16,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FloatingNavBar(
                    currentIndex: index,
                    onSelected: onSelected,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DesktopTabletSidebar extends StatelessWidget {
  const _DesktopTabletSidebar({
    required this.index,
    required this.onSelected,
    required this.compact,
    this.onDateEvents,
    this.dateEventsSelected = false,
  });

  final VoidCallback? onDateEvents;
  final bool dateEventsSelected;
  final int index;
  final ValueChanged<int> onSelected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final copy = CopyScope.of(context);
    final palette = AppPalette.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surface,
      child: SizedBox(
        width: compact
            ? R2DesktopMetrics.navCompactWidth
            : R2DesktopMetrics.navExpandedWidth,
        height: double.infinity,
        child: LayoutBuilder(
          builder: (context, bounds) => SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              compact ? 8 : 12,
              18,
              compact ? 8 : 12,
              12,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (bounds.maxHeight - 30).clamp(0.0, double.infinity),
              ),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: compact
                          ? MainAxisAlignment.center
                          : MainAxisAlignment.start,
                      children: [
                        BrandMark(
                          size: 34,
                          background: scheme.primaryContainer,
                          showBorder: false,
                        ),
                        if (!compact) ...[
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  LauncherBrand.forStyle(
                                    CopyScope.controllerOf(context).style,
                                  ).launcherName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  copy.appNameEn,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 22),
                    for (final destination in AppDestination.values)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: _entry(
                          label: copy.navLabel(destination),
                          icon: index == destination.index
                              ? destination.activeIcon
                              : destination.icon,
                          active: index == destination.index,
                          onTap: () => onSelected(destination.index),
                          scheme: scheme,
                          muted: palette.textSecondary,
                          theme: theme,
                        ),
                      ),
                    if (onDateEvents case final open?)
                      _entry(
                        label: '倒数日',
                        icon: Icons.event_available_outlined,
                        active: dateEventsSelected,
                        onTap: open,
                        scheme: scheme,
                        muted: palette.textSecondary,
                        theme: theme,
                      ),
                    const Spacer(),
                    const SizedBox(height: 12),
                    const Divider(height: 1),
                    const SizedBox(height: 10),
                    _entry(
                      label: copy.settingsTitle,
                      icon: Icons.settings_outlined,
                      active: false,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SettingsPage(),
                        ),
                      ),
                      scheme: scheme,
                      muted: palette.textSecondary,
                      theme: theme,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _entry({
    required String label,
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
    required ColorScheme scheme,
    required Color muted,
    required ThemeData theme,
  }) {
    final radius = BorderRadius.circular(R2DesktopMetrics.controlRadius);
    final color = active ? scheme.primary : muted;
    final item = Semantics(
      selected: active,
      button: true,
      label: compact ? label : null,
      child: Material(
        color: active ? scheme.primaryContainer : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: SizedBox(
            height: 40,
            child: Row(
              mainAxisAlignment: compact
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                if (!compact) const SizedBox(width: 11),
                Icon(icon, size: R2DesktopMetrics.iconSize, color: color),
                if (!compact) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: color,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return compact ? Tooltip(message: label, child: item) : item;
  }
}

class _ExpandedSidebar extends StatelessWidget {
  const _ExpandedSidebar({required this.index, required this.onSelected});

  final int index;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      child: SizedBox(
        width: 248,
        child: SafeArea(
          // 侧栏做成可滚动的：分屏、横屏小窗这类高度很紧的场景里，
          // 固定的 Column 会直接溢出（黄黑条纹），滚动才是兜底。
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 26, 14, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Padding(
                              padding: const EdgeInsets.only(
                                left: 10,
                                bottom: 28,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    copy.appNameCn,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'FocusFlow',
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(color: palette.textTertiary),
                                  ),
                                ],
                              ),
                            ),
                            for (final AppDestination d
                                in AppDestination.values)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Semantics(
                                  selected: index == d.index,
                                  child: Material(
                                    color: index == d.index
                                        ? scheme.primary.withValues(alpha: 0.12)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(14),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () => onSelected(d.index),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 13,
                                        ),
                                        child: Row(
                                          children: <Widget>[
                                            Icon(
                                              index == d.index
                                                  ? d.activeIcon
                                                  : d.icon,
                                              color: index == d.index
                                                  ? scheme.primary
                                                  : palette.textSecondary,
                                            ),
                                            const SizedBox(width: 14),
                                            Expanded(
                                              child: Text(copy.navLabel(d)),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 18),
                          child: TextButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (BuildContext context) =>
                                    const SettingsPage(),
                              ),
                            ),
                            icon: const Icon(Icons.settings_outlined),
                            label: Text(copy.settingsTitle),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 让任意页面可以切换到指定导航项（例如首页「查看全部」跳到计划页）。
class MainShellScope extends InheritedWidget {
  const MainShellScope({
    super.key,
    required this.onSelect,
    required super.child,
  });

  final ValueChanged<int> onSelect;

  static void goTo(BuildContext context, AppDestination destination) {
    final MainShellScope? scope = context
        .getInheritedWidgetOfExactType<MainShellScope>();
    scope?.onSelect(destination.index);
  }

  @override
  bool updateShouldNotify(MainShellScope oldWidget) =>
      onSelect != oldWidget.onSelect;
}

/// 保留所有子页面状态的分页容器，并在切换时做一次淡入。
class FadeIndexedStack extends StatefulWidget {
  const FadeIndexedStack({
    super.key,
    required this.index,
    required this.children,
    this.duration = const Duration(milliseconds: 220),
  });

  final int index;
  final List<Widget> children;
  final Duration duration;

  @override
  State<FadeIndexedStack> createState() => _FadeIndexedStackState();
}

class _FadeIndexedStackState extends State<FadeIndexedStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );

  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOut,
  );

  @override
  void didUpdateWidget(covariant FadeIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      // 用 IndexedStack 承载页面：所有页面都参与布局、只有当前页被绘制，
      // 页面状态（滚动位置、选中日期、输入内容）因此不会丢失。
      child: IndexedStack(
        index: widget.index,
        sizing: StackFit.expand,
        children: <Widget>[
          for (int i = 0; i < widget.children.length; i++)
            TickerMode(enabled: i == widget.index, child: widget.children[i]),
        ],
      ),
    );
  }
}
