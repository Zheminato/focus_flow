import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';

/// 一根柱子。
@immutable
class FocusBar {
  const FocusBar({
    required this.seconds,
    this.label = '',
    this.highlight = false,
    this.onTap,
  });

  /// 这一格的专注秒数
  final int seconds;

  /// 柱子下面的刻度文字（留空则不画）
  final String label;

  /// 是否需要强调（今天、被选中的那天）
  final bool highlight;

  final VoidCallback? onTap;
}

/// 纯手绘的柱状图。
///
/// 为什么不用图表库：这里只需要「一排高度不一的圆角矩形」，引入一个图表包
/// 会带来几百 KB 体积和一套额外的主题适配；自己画反而更容易跟主题色保持一致。
class FocusBarChart extends StatelessWidget {
  const FocusBarChart({
    super.key,
    required this.bars,
    this.height = 132,
    this.maxLabelCount = 8,
  });

  final List<FocusBar> bars;

  /// 图表区高度（不含刻度文字）
  final double height;

  /// 最多显示多少个刻度文字，超出的按间隔抽稀
  final int maxLabelCount;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppPalette palette = AppPalette.of(context);

    if (bars.isEmpty) {
      return SizedBox(height: height);
    }
    final int maxSeconds = bars.fold<int>(
      0,
      (int value, FocusBar bar) => math.max(value, bar.seconds),
    );
    final int labelEvery = math.max(1, (bars.length / maxLabelCount).ceil());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (int i = 0; i < bars.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 3),
                Expanded(
                  child: _Bar(
                    bar: bars[i],
                    maxSeconds: maxSeconds,
                    color: bars[i].highlight
                        ? scheme.primary
                        : scheme.primary.withValues(alpha: 0.42),
                    emptyColor: palette.track,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            for (int i = 0; i < bars.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: 3),
              // 月度图有 31 根柱子，每格只有 8px 宽。直接把 Text 塞进
              // Expanded 会把「16」压成「1」，所以用 OverflowBox 让文字按自身
              // 宽度排版、居中溢出，只靠抽稀保证相邻刻度不会挤在一起。
              // 外层 SizedBox 给定高度：这一行在列表里高度是无界的。
              Expanded(
                child: SizedBox(
                  height: 14,
                  child: OverflowBox(
                    // minWidth 必须归零：格子比 40 宽时（7 根柱子的日视图），
                    // 继承下来的 minWidth 会大于 maxWidth，约束非法。
                    minWidth: 0,
                    maxWidth: 40,
                    alignment: Alignment.center,
                    child: Text(
                      i % labelEvery == 0 || i == bars.length - 1
                          ? bars[i].label
                          : '',
                      maxLines: 1,
                      softWrap: false,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 9.5,
                        height: 1.2,
                        color: bars[i].highlight
                            ? scheme.primary
                            : palette.textTertiary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.bar,
    required this.maxSeconds,
    required this.color,
    required this.emptyColor,
  });

  final FocusBar bar;
  final int maxSeconds;
  final Color color;
  final Color emptyColor;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double full = constraints.maxHeight;
        // 有数据时至少 4px，保证「练了一分钟」也能看见一截
        final double ratio = maxSeconds <= 0 || bar.seconds <= 0
            ? 0
            : bar.seconds / maxSeconds;
        final double barHeight = bar.seconds <= 0
            ? 3
            : math.max(4, full * ratio);

        final Widget body = Align(
          alignment: Alignment.bottomCenter,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOut,
            height: barHeight,
            decoration: BoxDecoration(
              color: bar.seconds <= 0 ? emptyColor : color,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        );

        if (bar.onTap == null) {
          return body;
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: bar.onTap,
          child: body,
        );
      },
    );
  }
}
