import 'package:material_ui/material_ui.dart';

import 'timer_controller.dart';

/// 向下提供 [TimerController]。
///
/// 挂在整个应用根部（见 `app.dart`），因此切换页面不会影响正在进行的计时：
/// 计时状态存在控制器里，不跟着页面一起销毁。
class TimerScope extends InheritedNotifier<TimerController> {
  const TimerScope({
    super.key,
    required TimerController controller,
    required super.child,
  }) : super(notifier: controller);

  /// 读取控制器（同时建立依赖，计时每秒刷新时只重建依赖它的组件）
  static TimerController of(BuildContext context) {
    final TimerScope? scope =
        context.dependOnInheritedWidgetOfExactType<TimerScope>();
    assert(scope != null, 'TimerScope 未挂载到 Widget 树上，请检查 app.dart');
    return scope!.notifier!;
  }

  /// 只取控制器、不建立依赖（用于事件回调里调用方法）
  static TimerController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<TimerScope>()
        ?.notifier;
  }
}
