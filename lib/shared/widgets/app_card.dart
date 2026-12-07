import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_motion.dart';
import '../../app/theme/app_palette.dart';
import '../../app/theme/app_theme.dart';

/// 通用卡片容器：统一圆角、描边与轻微阴影。
///
/// 全站卡片都通过它渲染，改一处即可统一视觉。
///
/// V1.1.1 起可点的卡片多了一层按压反馈：按下时整张卡片缩到 98.5%，
/// 抬起立刻回弹。缩放走 [Transform] 语义，不参与布局，卡片尺寸与
/// 相邻元素间距在动画前后完全一致。
class AppCard extends StatefulWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = AppDimens.cardPadding,
    this.color,
    this.radius = AppDimens.cardRadius,
    this.onTap,
    this.onLongPress,
    this.showBorder = true,
    this.showShadow = true,
    this.pressEffect = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final double radius;
  final VoidCallback? onTap;

  /// 长按（V0.4.0 起用于「长按卡片进入编辑」）
  final VoidCallback? onLongPress;
  final bool showBorder;
  final bool showShadow;

  /// 是否启用按压缩放。只读卡片（没有 onTap / onLongPress）自动忽略。
  final bool pressEffect;

  @override
  State<AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<AppCard> {
  bool _pressed = false;

  bool get _interactive => widget.onTap != null || widget.onLongPress != null;

  void _onHighlightChanged(bool highlighted) {
    if (!widget.pressEffect || !_interactive || _pressed == highlighted) {
      return;
    }
    setState(() => _pressed = highlighted);
  }

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final BorderRadius shape = BorderRadius.circular(widget.radius);

    Widget content = Ink(
      decoration: BoxDecoration(
        color: widget.color ?? palette.card,
        borderRadius: shape,
        border: widget.showBorder ? Border.all(color: palette.border) : null,
      ),
      child: Padding(padding: widget.padding, child: widget.child),
    );

    if (_interactive) {
      content = InkWell(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onHighlightChanged: _onHighlightChanged,
        borderRadius: shape,
        child: content,
      );
    }

    final Widget card = Container(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: widget.showShadow
            ? <BoxShadow>[
                BoxShadow(
                  color: palette.shadow,
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                  spreadRadius: -12,
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: content,
      ),
    );

    if (!_interactive || !widget.pressEffect) {
      return card;
    }
    return AnimatedScale(
      scale: _pressed ? AppMotion.pressScale : 1,
      // 按下跟手（90ms），抬起稍慢（150ms）并用 easeOutBack 轻微过冲，
      // 形成「弹回」而不是「闪一下」。
      duration: _pressed
          ? AppMotion.pressIn(context)
          : AppMotion.pressOut(context),
      curve: _pressed ? AppMotion.standard : AppMotion.spring,
      child: card,
    );
  }
}
