import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'theme_controller.dart';

/// 向下提供 [AppState]，状态变化时自动重建依赖它的页面。
///
/// 用法：`AppScope.of(context).tasks`
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({
    super.key,
    required AppState state,
    required super.child,
  }) : super(notifier: state);

  static AppState of(BuildContext context) {
    final AppScope? scope =
        context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope 未挂载到 Widget 树上，请检查 app.dart');
    return scope!.notifier!;
  }
}

/// 向下提供 [ThemeController]，供任意页面切换主题。
class ThemeScope extends InheritedNotifier<ThemeController> {
  const ThemeScope({
    super.key,
    required ThemeController controller,
    required super.child,
  }) : super(notifier: controller);

  static ThemeController of(BuildContext context) {
    final ThemeScope? scope =
        context.dependOnInheritedWidgetOfExactType<ThemeScope>();
    assert(scope != null, 'ThemeScope 未挂载到 Widget 树上，请检查 app.dart');
    return scope!.notifier!;
  }
}
