import 'package:material_ui/material_ui.dart';

import '../../shared/widgets/motion.dart';
import '../copy/app_copy.dart';
import '../copy/copy_provider.dart';
import '../theme/app_motion.dart';
import '../theme/app_palette.dart';
import 'app_destination.dart';

/// 悬浮式底部导航栏（Material 3 风格）。
///
/// 设计要点：
/// - 圆角胶囊 + 与屏幕边缘留白，不与屏幕底部硬贴；
/// - 轻微阴影建立层次；
/// - 选中项背后是一个**独立的滑块**：切换时从上一项平移到下一项，
///   而不是每一项各自淡入淡出（V1.1.1 之前就是这样，看不出「移动」）。
///
/// 滑块用 [AnimatedPositioned] 而不是 [AnimatedAlign]：宽度固定为「一项」，
/// 位置按索引算，不参与 Row 的布局，图标与文字不会被推动。
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.currentIndex,
    required this.onSelected,
  });

  final int currentIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final List<AppDestination> destinations = AppDestination.values;
    final Duration duration = AppMotion.of(context, AppMotion.base);

    return Container(
      height: 68,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(34),
        border: Border.all(color: palette.border),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: palette.shadow,
            blurRadius: 30,
            offset: const Offset(0, 14),
            spreadRadius: -6,
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double itemWidth = constraints.maxWidth / destinations.length;
          return Stack(
            children: <Widget>[
              // 滑块永远只画一个：换页时它从旧位置滑到新位置。
              // 尺寸取整项宽度，所以「选中区域」与点击区域天然对齐。
              AnimatedPositioned(
                duration: duration,
                curve: AppMotion.standard,
                left: currentIndex * itemWidth,
                top: 0,
                bottom: 0,
                width: itemWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: scheme.primary.withValues(alpha: 0.18),
                    ),
                  ),
                ),
              ),
              Row(
                children: <Widget>[
                  for (int i = 0; i < destinations.length; i++)
                    Expanded(
                      child: _NavItem(
                        destination: destinations[i],
                        selected: i == currentIndex,
                        onTap: () => onSelected(i),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final AppDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppCopy copy = CopyScope.of(context);
    final String label = copy.navLabel(destination);
    final Color foreground = selected ? scheme.primary : palette.textTertiary;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(28),
        // 导航项只有 21px 的图标和 10px 的文字，按卡片的 4% 缩放几乎看不出来，
        // 这里用 0.88（12%）才够明显；缩放只作用于内容，滑块与点击区域不动。
        child: MotionPress(
          scale: 0.88,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              // 选中态换的是图标本身（实心 / 线框），做一次淡入 + 弹开，
              // 而不是硬切换；未选中时也只是同一个图标的另一种笔画。
              MotionIconSwitch(
                icon: selected ? destination.activeIcon : destination.icon,
                size: 21,
                color: foreground,
              ),
              const SizedBox(height: 3),
              AnimatedDefaultTextStyle(
                duration: AppMotion.of(context, AppMotion.quick),
                curve: AppMotion.standard,
                style: TextStyle(
                  fontSize: 10,
                  height: 1.15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: foreground,
                ),
                child: Text(label, maxLines: 1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
