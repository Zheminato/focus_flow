import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_motion.dart';

/// 按压反馈：手指按下的瞬间轻微缩小，抬起 / 滑走立刻回弹。
///
/// 为什么不用 [GestureDetector]：它要参与手势竞技场，和外层的 [InkWell]
/// 抢同一个 tap，结果是内层赢了、外层收到 cancel，按下去只闪一下就弹回。
/// [Listener] 只监听指针事件、不参与竞技，内层的水波纹完全不受影响。
///
/// 为什么不用 [Transform.scale] 之外的方案：缩放不参与布局，卡片、按钮
/// 的位置与占位在动画前后完全一致，不会把相邻元素挤开。
class MotionPress extends StatefulWidget {
  const MotionPress({
    super.key,
    required this.child,
    this.enabled = true,
    this.scale = AppMotion.pressScale,
  });

  final Widget child;

  /// 关掉后完全退化成透明包装（例如禁用状态的按钮）
  final bool enabled;

  final double scale;

  @override
  State<MotionPress> createState() => _MotionPressState();
}

class _MotionPressState extends State<MotionPress> {
  /// 超过这个位移就认为用户在滚动列表，不是在按这一项
  static const double _slop = 18;

  bool _pressed = false;
  Offset? _origin;

  void _down(PointerDownEvent event) {
    if (!widget.enabled) {
      return;
    }
    _origin = event.position;
    setState(() => _pressed = true);
  }

  void _move(PointerMoveEvent event) {
    if (!_pressed || _origin == null) {
      return;
    }
    if ((event.position - _origin!).distance > _slop) {
      setState(() => _pressed = false);
    }
  }

  void _release() {
    _origin = null;
    if (_pressed) {
      setState(() => _pressed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1,
        duration: _pressed
            ? AppMotion.pressIn(context)
            : AppMotion.pressOut(context),
        curve: _pressed ? AppMotion.standard : AppMotion.spring,
        child: widget.child,
      ),
    );
  }
}

/// 行级按压：按下时叠一层很淡的底色，不改尺寸。
///
/// 计划行、四象限行这类「卡片里的一行」用它：行内是正文文字，
/// 整行缩 4% 会显得字在抖、还会和卡片里的分隔线错位；一层浅色覆盖
/// 既能明确「按到了」，又不破坏排版。
class MotionPressTint extends StatefulWidget {
  const MotionPressTint({
    super.key,
    required this.child,
    this.radius = 14,
    this.enabled = true,
  });

  final Widget child;

  /// 覆盖色的圆角，需要与行的圆角一致
  final double radius;

  final bool enabled;

  @override
  State<MotionPressTint> createState() => _MotionPressTintState();
}

class _MotionPressTintState extends State<MotionPressTint> {
  static const double _slop = 18;

  bool _pressed = false;
  Offset? _origin;

  void _down(PointerDownEvent event) {
    if (!widget.enabled) {
      return;
    }
    _origin = event.position;
    setState(() => _pressed = true);
  }

  void _move(PointerMoveEvent event) {
    if (!_pressed || _origin == null) {
      return;
    }
    if ((event.position - _origin!).distance > _slop) {
      setState(() => _pressed = false);
    }
  }

  void _release() {
    _origin = null;
    if (_pressed) {
      setState(() => _pressed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: AnimatedContainer(
        duration: _pressed
            ? AppMotion.pressIn(context)
            : AppMotion.pressOut(context),
        curve: AppMotion.standard,
        // 用 foregroundDecoration 盖在内容之上：行本身是透明的，
        // 只在 background 上刷色会被卡片底色挡住看不见。
        foregroundDecoration: BoxDecoration(
          color: _pressed
              ? scheme.primary.withValues(alpha: 0.08)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(widget.radius),
        ),
        child: widget.child,
      ),
    );
  }
}

/// 入场：淡入 + 轻微上移，整块内容只播一次。
///
/// 用 [Transform.translate] 而不是 [AnimatedPadding] / [AnimatedPositioned]：
/// 位移不参与布局，入场过程中下方内容不会跟着浮动。
class MotionEnter extends StatefulWidget {
  const MotionEnter({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = AppMotion.base,
    this.lift = AppMotion.lift,
    this.curve = AppMotion.standard,
    this.enabled = true,
  });

  final Widget child;

  /// 延迟启动（列表错峰用）
  final Duration delay;

  final Duration duration;

  /// 初始下移距离，0 表示只淡入不位移
  final double lift;

  final Curve curve;

  /// 关掉后直接显示终态（例如「减少动态效果」场景里由外层统一处理）
  final bool enabled;

  @override
  State<MotionEnter> createState() => _MotionEnterState();
}

class _MotionEnterState extends State<MotionEnter>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  Timer? _timer;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scheduled) {
      return;
    }
    _scheduled = true;
    // MediaQuery 只能在这里读：initState 阶段还不允许依赖 InheritedWidget。
    if (!widget.enabled || AppMotion.reduce(context)) {
      _controller.value = 1;
      return;
    }
    if (widget.delay == Duration.zero) {
      _controller.forward();
      return;
    }
    _timer = Timer(widget.delay, () {
      if (mounted) {
        _controller.forward();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // child 走 AnimatedBuilder 的 child 参数：动画每帧只重建这层包装，
    // 内容子树不参与重建。
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (BuildContext context, Widget? child) {
        final double t = widget.curve.transform(
          _controller.value.clamp(0.0, 1.0),
        );
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1 - t) * widget.lift),
            child: child,
          ),
        );
      },
    );
  }
}

/// 列表错峰入场：第 [index] 条按规范给一点延迟。
///
/// 只对前若干条生效（[AppMotion.staggerLimit]），长列表末尾不会等太久。
class MotionListItem extends StatelessWidget {
  const MotionListItem({
    super.key,
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MotionEnter(
      delay: AppMotion.stagger(context, index),
      child: child,
    );
  }
}

/// 弹层内容入场：底部弹窗打开后，内部内容再做一次很轻的淡入上移。
///
/// 系统本身已经给了 sheet 的上滑，这里只补「内容就位」的一点点层次，
/// 幅度比页面入场更小，避免叠加出拖沓感。
class MotionSheetIn extends StatefulWidget {
  const MotionSheetIn({super.key, required this.child});

  final Widget child;

  @override
  State<MotionSheetIn> createState() => _MotionSheetInState();
}

class _MotionSheetInState extends State<MotionSheetIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.slow,
  );

  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scheduled) {
      return;
    }
    _scheduled = true;
    if (AppMotion.reduce(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (BuildContext context, Widget? child) {
        final double t = AppMotion.standard.transform(
          _controller.value.clamp(0.0, 1.0),
        );
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 6),
            child: child,
          ),
        );
      },
    );
  }
}

/// 内容切换：淡出旧的、淡入新的，并带一点纵向位置差。
///
/// 用于「同一块区域换了内容」的场景（日历换月、统计换区间、设置项切换）。
/// 调用方只要给它不同的 [childKey]，剩下的交给这里。
class MotionCrossFade extends StatelessWidget {
  const MotionCrossFade({
    super.key,
    required this.child,
    required this.childKey,
    this.duration = AppMotion.base,
    this.alignment = Alignment.topCenter,
  });

  final Widget child;

  /// 内容身份：换了它才会触发一次交叉淡入
  final Key childKey;

  final Duration duration;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final Duration fixed = AppMotion.of(context, duration);
    if (fixed == Duration.zero) {
      return child;
    }
    return AnimatedSwitcher(
      duration: fixed,
      reverseDuration: AppMotion.of(context, AppMotion.quick),
      switchInCurve: AppMotion.standard,
      switchOutCurve: AppMotion.exit,
      layoutBuilder: (
        Widget? currentChild,
        List<Widget> previousChildren,
      ) {
        return Stack(
          alignment: alignment,
          children: <Widget>[
            ...previousChildren,
            ?currentChild,
          ],
        );
      },
      transitionBuilder: (Widget child, Animation<double> animation) {
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.02),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: KeyedSubtree(key: childKey, child: child),
    );
  }
}

/// 图标切换：淡入淡出 + 轻微缩放，用于选中态换图标的地方。
class MotionIconSwitch extends StatelessWidget {
  const MotionIconSwitch({
    super.key,
    required this.icon,
    this.size,
    this.color,
  });

  final IconData icon;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Duration fixed = AppMotion.of(context, AppMotion.quick);
    final Widget child = Icon(icon, size: size, color: color);
    if (fixed == Duration.zero) {
      return child;
    }
    return AnimatedSwitcher(
      duration: fixed,
      switchInCurve: AppMotion.spring,
      switchOutCurve: AppMotion.exit,
      transitionBuilder: (Widget child, Animation<double> animation) {
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.86, end: 1).animate(animation),
            child: child,
          ),
        );
      },
      child: KeyedSubtree(key: ValueKey<IconData>(icon), child: child),
    );
  }
}

/// 数字变化：从旧值滚到新值。
///
/// 只用于「计数」这种本身就代表增量的地方（今日完成 2/5、四象限条目数）。
/// 计时读数不走这里：时间准确性由计时逻辑负责，读数必须逐秒精确，
/// 不能被补间动画拖慢。
class MotionNumber extends StatefulWidget {
  const MotionNumber({
    super.key,
    required this.value,
    this.style,
    this.format,
    this.duration = AppMotion.emphasis,
  });

  final int value;
  final TextStyle? style;

  /// 自定义格式化（默认直接转字符串）
  final String Function(int value)? format;

  final Duration duration;

  @override
  State<MotionNumber> createState() => _MotionNumberState();
}

class _MotionNumberState extends State<MotionNumber>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );

  late double _from = widget.value.toDouble();
  late double _to = widget.value.toDouble();
  bool _reduce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = AppMotion.reduce(context);
    if (_reduce) {
      _from = widget.value.toDouble();
      _to = widget.value.toDouble();
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant MotionNumber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) {
      return;
    }
    if (_reduce) {
      _from = widget.value.toDouble();
      _to = widget.value.toDouble();
      _controller.value = 1;
      return;
    }
    // 从当前显示的数值继续滚，连点两次不会跳回上一次的起点
    _from = _current;
    _to = widget.value.toDouble();
    _controller.duration = widget.duration;
    _controller.forward(from: 0);
  }

  double get _current =>
      _from + (_to - _from) * AppMotion.emphasisCurve.transform(_controller.value);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String Function(int value) format =
        widget.format ?? (int value) => '$value';
    if (_reduce) {
      return Text(format(widget.value), style: widget.style);
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        return Text(format(_current.round()), style: widget.style);
      },
    );
  }
}

/// 展开 / 收起时旋转的箭头。
class MotionChevron extends StatelessWidget {
  const MotionChevron({
    super.key,
    required this.expanded,
    this.size = 16,
    this.color,
    this.icon = Icons.expand_more_rounded,
  });

  final bool expanded;
  final double size;
  final Color? color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return AnimatedRotation(
      turns: expanded ? 0.5 : 0,
      duration: AppMotion.of(context, AppMotion.quick),
      curve: AppMotion.standard,
      child: Icon(icon, size: size, color: color),
    );
  }
}
