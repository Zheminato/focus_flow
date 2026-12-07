import 'package:material_ui/material_ui.dart';

/// 底部导航的五个入口。
///
/// 顺序即展示顺序，索引与 `FadeIndexedStack` 中的页面一一对应。
///
/// 文案不写在这里：由 `AppCopy.navLabel` 提供，方便双文案风格分别表达。
enum AppDestination {
  home(icon: Icons.home_outlined, activeIcon: Icons.home_rounded),
  plans(icon: Icons.event_note_outlined, activeIcon: Icons.event_note_rounded),
  quadrants(icon: Icons.grid_view_outlined, activeIcon: Icons.grid_view_rounded),
  inbox(icon: Icons.inbox_outlined, activeIcon: Icons.inbox_rounded),
  tasks(icon: Icons.timer_outlined, activeIcon: Icons.timer_rounded);

  const AppDestination({required this.icon, required this.activeIcon});

  /// 未选中图标
  final IconData icon;

  /// 选中图标
  final IconData activeIcon;
}
