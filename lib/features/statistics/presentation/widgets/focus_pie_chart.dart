import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/theme/app_motion.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../domain/focus_stats.dart';

/// 今日专注分布：环形图 + 可点图例。
///
/// 手绘而不是引图表库：
/// - 只画一圈圆环，`CustomPainter` 几十行就够，省下几百 KB；
/// - 颜色直接由当前主色派生，浅色 / 深色 / 六套预设 / 自定义色都能自动协调。
///
/// 交互：点扇区或图例选中一项，圆心显示「名称 + 时长 + 占比」。
/// 选中状态放在调用方，页面切换 / 主题变化都不会丢。
class FocusPieChart extends StatelessWidget {
  const FocusPieChart({
    super.key,
    required this.slices,
    required this.selected,
    required this.onSelect,
    required this.copy,
    this.size = 150,
  });

  final List<FocusSlice> slices;

  /// 当前选中的下标（0 起）
  final int selected;

  final ValueChanged<int> onSelect;
  final AppCopy copy;

  /// 圆环直径
  final double size;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final List<Color> colors = palette.chartColors(slices.length);
    final int index = selected.clamp(0, math.max(0, slices.length - 1));
    final FocusSlice? active = slices.isEmpty ? null : slices[index];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Center(
          child: SizedBox(
            width: size,
            height: size,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (TapDownDetails details) =>
                  _handleTap(details.localPosition, index),
              child: TweenAnimationBuilder<double>(
                // 首次出现时从 12 点方向顺时针「长」出来，之后只跟数据走，
                // 点扇区、换选中项都不会重播。
                tween: Tween<double>(begin: 0, end: 1),
                duration: AppMotion.of(context, AppMotion.emphasis),
                curve: AppMotion.standard,
                child: Center(
                  child: active == null
                      ? const SizedBox.shrink()
                      // 圆心可用宽度 = 内圆直径，留一点余量再排版：
                      // 名称超出就折成两行 / 省略，不让字压到圆环上。
                      : SizedBox(
                          width: size * 0.66,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                active.isOther ? copy.statsOther : active.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.25,
                                  fontWeight: FontWeight.w500,
                                  color: palette.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                DateLabels.duration(active.minutes),
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 15,
                                  height: 1.2,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.2,
                                  color: scheme.primary,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                DateLabels.percent(active.ratio),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  height: 1.2,
                                  color: palette.textTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
                builder: (
                  BuildContext context,
                  double progress,
                  Widget? center,
                ) {
                  return CustomPaint(
                    painter: _PiePainter(
                      slices: slices,
                      colors: colors,
                      selected: index,
                      track: palette.track,
                      otherColor: palette.textTertiary.withValues(alpha: 0.45),
                      gap: 0.018,
                      progress: progress,
                    ),
                    child: Center(child: center),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        for (int i = 0; i < slices.length; i++)
          _LegendRow(
            slice: slices[i],
            color: slices[i].isOther
                ? palette.textTertiary.withValues(alpha: 0.45)
                : colors[i],
            selected: i == index,
            copy: copy,
            onTap: () => onSelect(i),
          ),
      ],
    );
  }

  /// 点圆环时按角度找对应的扇区。
  ///
  /// 命中范围只保留圆环本身（半径 ±16），点圆心文字不会误触发别的块。
  void _handleTap(Offset position, int current) {
    if (slices.length <= 1) {
      onSelect(0);
      return;
    }
    final Offset center = Offset(size / 2, size / 2);
    final Offset delta = position - center;
    final double radius = size / 2 - 9;
    if ((delta.distance - radius).abs() > 18) {
      return;
    }
    // 12 点方向为 0，顺时针递增，与绘制顺序一致
    double angle = math.atan2(delta.dy, delta.dx) + math.pi / 2;
    if (angle < 0) {
      angle += math.pi * 2;
    }
    double cursor = 0;
    for (int i = 0; i < slices.length; i++) {
      final double sweep = math.max(
        0.035,
        slices[i].ratio * math.pi * 2,
      );
      if (angle >= cursor && angle < cursor + sweep) {
        onSelect(i);
        return;
      }
      cursor += sweep;
    }
    // 浮点误差留下的缝：归到最后一块
    onSelect(slices.length - 1);
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.slice,
    required this.color,
    required this.selected,
    required this.copy,
    required this.onTap,
  });

  final FocusSlice slice;
  final Color color;
  final bool selected;
  final AppCopy copy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
        child: Row(
          children: <Widget>[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                slice.isOther ? copy.statsOther : slice.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.3,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? scheme.primary : palette.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              copy.statsSliceValue(
                DateLabels.duration(slice.minutes),
                DateLabels.percent(slice.ratio),
              ),
              style: TextStyle(
                fontSize: 11,
                height: 1.3,
                color: selected ? scheme.primary : palette.textTertiary,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PiePainter extends CustomPainter {
  const _PiePainter({
    required this.slices,
    required this.colors,
    required this.selected,
    required this.track,
    required this.otherColor,
    required this.gap,
    this.progress = 1,
  });

  final List<FocusSlice> slices;
  final List<Color> colors;
  final int selected;
  final Color track;
  final Color otherColor;
  final double gap;

  /// 0~1：已画出的角度占比，用于首次出现的生长动画
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = math.min(size.width, size.height) / 2 - 9;
    if (radius <= 0) {
      return;
    }

    final Paint base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 15
      ..color = track;
    canvas.drawCircle(center, radius, base);

    final double total = slices.fold<double>(
      0,
      (double sum, FocusSlice slice) => sum + slice.ratio,
    );
    if (total <= 0) {
      return;
    }

    // 从 12 点方向顺时针画；最小角保证极小的块也能被看见、被点到
    final double limit = progress.clamp(0.0, 1.0) * math.pi * 2;
    double drawn = 0;
    double start = -math.pi / 2;
    for (int i = 0; i < slices.length; i++) {
      final FocusSlice slice = slices[i];
      final double sweep = math.max(
        0.035,
        (slice.ratio / total) * math.pi * 2,
      );
      final double available = limit - drawn;
      if (available <= 0) {
        break;
      }
      final bool isSelected = i == selected;
      final Paint paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 21 : 15
        ..strokeCap = StrokeCap.butt
        ..color = slice.isOther ? otherColor : colors[i];
      final double inset = gap / 2;
      // 生长过程中，最后一块只画到当前进度为止
      final double arc = math.min(math.max(0, sweep - gap), available);
      if (arc > 0) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          start + inset,
          arc,
          false,
          paint,
        );
      }
      drawn += sweep;
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _PiePainter oldDelegate) {
    return oldDelegate.selected != selected ||
        oldDelegate.slices != slices ||
        oldDelegate.colors != colors ||
        oldDelegate.track != track ||
        oldDelegate.progress != progress;
  }
}
