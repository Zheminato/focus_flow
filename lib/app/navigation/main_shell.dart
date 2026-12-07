import 'package:material_ui/material_ui.dart';

import '../../features/home/presentation/home_page.dart';
import '../../features/inbox/presentation/inbox_page.dart';
import '../../features/plans/presentation/plans_page.dart';
import '../../features/quadrants/presentation/quadrants_page.dart';
import '../../features/tasks/presentation/tasks_page.dart';
import '../../features/settings/presentation/settings_page.dart';
import '../copy/copy_provider.dart';
import '../theme/app_motion.dart';
import '../theme/app_palette.dart';
import 'app_destination.dart';
import 'floating_nav_bar.dart';

/// 应用外壳：五个主页面（首页 / 计划 / 四象限 / 收集箱 / 计时）+ 悬浮底部导航。
///
/// 统计不在底栏：它属于低频页面，入口在首页右上角的小圆钮里。
///
/// 使用 [FadeIndexedStack] 承载页面，保证切换时页面状态（滚动位置、选中日期、
/// 输入内容等）不丢失，同时带一个很轻的淡入过渡。
class MainShell extends StatefulWidget {
  const MainShell({super.key, this.requested});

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

  @override
  void initState() {
    super.initState();
    widget.requested?.addListener(_onRequested);
  }

  @override
  void didUpdateWidget(covariant MainShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.requested != widget.requested) {
      oldWidget.requested?.removeListener(_onRequested);
      widget.requested?.addListener(_onRequested);
    }
  }

  @override
  void dispose() {
    widget.requested?.removeListener(_onRequested);
    super.dispose();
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
        final Widget content = MainShellScope(
          hasBottomNav: !tablet,
          onSelect: _select,
          child: _PhoneBody(
            index: _currentIndex,
            onSelected: _select,
            showBottomNav: !tablet,
            // 平板上键盘弹出时不让内容区跟着缩：五个页面都在 IndexedStack 里，
            // 每帧按新的高度重排一遍就是输入法动画掉帧的来源。
            resizeToAvoidBottomInset: !tablet,
          ),
        );
        if (!tablet) return content;
        return Scaffold(
          // 侧栏是定高的 Column，body 一缩就会溢出，桌面上那条黄黑条纹就是它。
          // 内容区自己也不用跟着缩（页面里的输入框都在顶部或弹层里）。
          resizeToAvoidBottomInset: false,
          body: Row(
            children: <Widget>[
              if (wide)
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
              Expanded(child: content),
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
  });

  final int index;
  final ValueChanged<int> onSelected;
  final bool showBottomNav;
  final bool resizeToAvoidBottomInset;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return Scaffold(
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            // 内容区整体上缩到导航栏之上。
            //
            // 只给页面 ListView 加底部 padding 是不够的：内容不到一屏时
            // ListView 根本不滚动，padding 形同虚设，最后一张卡片照样被
            // 悬浮导航栏压住（计划页的「这一天还没有计划」就是这么被遮的）。
            child: Padding(
              padding: EdgeInsets.only(
                bottom: showBottomNav
                    ? MediaQuery.viewPaddingOf(context).bottom + 78
                    : 0,
              ),
              child: FadeIndexedStack(
                index: index,
                children: const <Widget>[
                  HomePage(),
                  PlansPage(),
                  QuadrantsPage(),
                  InboxPage(),
                  TasksPage(),
                ],
              ),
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
    required this.hasBottomNav,
    required super.child,
  });

  final ValueChanged<int> onSelect;

  /// 当前内容区是否已经为底部导航（含系统手势区）留过白。
  ///
  /// 页面内的悬浮条用它决定还要不要再加一次安全区：手机上内容区已经避开
  /// 导航栏，再加 viewPadding 就会把计时条抬得过高；平板上没有底栏，才需要
  /// 自己避开手势区。
  final bool hasBottomNav;

  static void goTo(BuildContext context, AppDestination destination) {
    final MainShellScope? scope = context
        .getInheritedWidgetOfExactType<MainShellScope>();
    scope?.onSelect(destination.index);
  }

  static bool hasBottomNavOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MainShellScope>()?.hasBottomNav ??
      false;

  @override
  bool updateShouldNotify(MainShellScope oldWidget) =>
      onSelect != oldWidget.onSelect || hasBottomNav != oldWidget.hasBottomNav;
}

/// 保留所有子页面状态的分页容器，并在切换时做一次淡入。
///
/// V1.1.1：淡入的同时给 1.2% 的纵向位移（约 10vp），让「换页」有方向感。
/// 位移用 [SlideTransition] 实现，不参与布局，IndexedStack 的尺寸、
/// 各页面滚动位置都与之前完全一致。
class FadeIndexedStack extends StatefulWidget {
  const FadeIndexedStack({
    super.key,
    required this.index,
    required this.children,
    this.duration = AppMotion.base,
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
    curve: AppMotion.enter,
  );

  late final Animation<Offset> _offset = Tween<Offset>(
    begin: const Offset(0, 0.012),
    end: Offset.zero,
  ).animate(
    CurvedAnimation(parent: _controller, curve: AppMotion.standard),
  );

  @override
  void didUpdateWidget(covariant FadeIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      if (AppMotion.reduce(context)) {
        _controller.value = 1;
        return;
      }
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
    // 用 IndexedStack 承载页面：所有页面都参与布局、只有当前页被绘制，
    // 页面状态（滚动位置、选中日期、输入内容）因此不会丢失。
    final Widget stack = IndexedStack(
      index: widget.index,
      sizing: StackFit.expand,
      children: <Widget>[
        for (int i = 0; i < widget.children.length; i++)
          TickerMode(enabled: i == widget.index, child: widget.children[i]),
      ],
    );

    if (AppMotion.reduce(context)) {
      return stack;
    }
    return SlideTransition(
      position: _offset,
      child: FadeTransition(opacity: _opacity, child: stack),
    );
  }
}
