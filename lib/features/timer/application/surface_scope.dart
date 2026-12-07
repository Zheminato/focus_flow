import 'package:material_ui/material_ui.dart';

import 'timer_surface_sync.dart';

/// 把「通知栏 / 小组件」同步器放进 Widget 树，设置页可以查权限、改设置。
///
/// 用 [InheritedWidget] 而不是 [InheritedNotifier]：这个对象不驱动界面刷新，
/// 状态变化由计时控制器与设置页自己管理。
class SurfaceScope extends InheritedWidget {
  const SurfaceScope({super.key, required this.sync, required super.child});

  final TimerSurfaceSync sync;

  static TimerSurfaceSync? maybeOf(BuildContext context) {
    return context.getInheritedWidgetOfExactType<SurfaceScope>()?.sync;
  }

  @override
  bool updateShouldNotify(SurfaceScope oldWidget) => oldWidget.sync != sync;
}
