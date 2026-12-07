import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_copy.dart';
import 'app_copy_style.dart';
import 'lazy_copy.dart';
import 'minimal_copy.dart';

/// 文案风格注册表。
///
/// 新增第三套风格时，只在这里加一行映射即可，页面代码无需改动。
class AppCopyRegistry {
  const AppCopyRegistry._();

  static const Map<AppCopyStyle, AppCopy> _copies = <AppCopyStyle, AppCopy>{
    AppCopyStyle.minimal: MinimalCopy(),
    AppCopyStyle.lazy: LazyCopy(),
  };

  /// 取出某个风格对应的文案实现
  static AppCopy of(AppCopyStyle style) =>
      _copies[style] ?? const MinimalCopy();
}

/// 文案风格控制器：持有当前风格、对外暴露 [AppCopy]，并负责本地持久化。
///
/// 只影响界面文案，不触碰任何业务数据（待办、计时、主题都不受影响）。
class CopyController extends ChangeNotifier {
  CopyController({AppCopyStyle initialStyle = AppCopyStyle.minimal})
      : _style = initialStyle;

  /// 本地存储的 key
  static const String prefsKey = 'focus_flow.copy_style';

  AppCopyStyle _style;
  bool _storageAvailable = true;

  AppCopyStyle get style => _style;

  /// 当前风格对应的文案实现
  AppCopy get copy => AppCopyRegistry.of(_style);

  /// 本地存储是否可用（不可用时设置页会给出明确提示）
  bool get storageAvailable => _storageAvailable;

  /// 启动时读取已保存的风格；读取失败保持默认，不影响应用启动。
  Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _style = AppCopyStyle.fromStorage(prefs.getString(prefsKey));
    } catch (_) {
      _storageAvailable = false;
    }
    notifyListeners();
  }

  /// 切换风格：先更新界面，再异步落盘。
  ///
  /// 返回是否成功写入本地存储；失败时由调用方提示用户。
  Future<bool> setStyle(AppCopyStyle style) async {
    if (_style != style) {
      _style = style;
      notifyListeners();
    }
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, style.storageValue);
      _storageAvailable = true;
      return true;
    } catch (_) {
      _storageAvailable = false;
      return false;
    }
  }
}

/// 向下提供 [CopyController]。
///
/// 任意页面通过 `final AppCopy copy = CopyScope.of(context);` 读取文案，
/// 风格切换时依赖它的 Widget 会自动重建。
class CopyScope extends InheritedNotifier<CopyController> {
  const CopyScope({
    super.key,
    required CopyController controller,
    required super.child,
  }) : super(notifier: controller);

  /// 读取当前文案（同时建立依赖关系）
  static AppCopy of(BuildContext context) {
    final CopyScope? scope =
        context.dependOnInheritedWidgetOfExactType<CopyScope>();
    assert(scope != null, 'CopyScope 未挂载到 Widget 树上，请检查 app.dart');
    return scope!.notifier!.copy;
  }

  /// 读取控制器（用于切换风格）
  static CopyController controllerOf(BuildContext context) {
    final CopyScope? scope =
        context.dependOnInheritedWidgetOfExactType<CopyScope>();
    assert(scope != null, 'CopyScope 未挂载到 Widget 树上，请检查 app.dart');
    return scope!.notifier!;
  }
}
