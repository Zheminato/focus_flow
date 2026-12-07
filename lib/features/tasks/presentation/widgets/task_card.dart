import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/task_item.dart';
import '../../../../shared/models/tag.dart';
import '../../../../shared/utils/timer_summary.dart';
import '../../../../shared/widgets/motion.dart';

/// 计时页的一张卡片（参考番茄 Todo 的整宽横幅样式）。
///
/// 计时项是「可以反复用的科目」：高数 45 分钟、英语 45 分钟……
/// 所以这里没有「完成 / 划掉」的概念，任何时候都能再点一次开始。
///
/// 交互约定：
/// - 点「开始」：按这一项保存的配置启动计时；
/// - 点卡片其余位置：打开编辑；
/// - 长按：进入多选（再点其它卡片可继续勾选），与计时集列表一致。
///
/// 配色跟着主题走：卡片渐变取当前配色的 `heroGradient`，不再按象限取色。
/// 计时项本来就不属于任何象限，颜色只承担「好看、读得清」的职责。
class TaskCard extends StatelessWidget {
  const TaskCard({
    super.key,
    required this.task,
    required this.onStart,
    required this.onEdit,
    required this.onLongPress,
    this.selectionMode = false,
    this.selected = false,
    this.isSample = false,
    this.onToggle,
    this.tags = const <Tag>[],
  });

  final TaskItem task;

  /// 这条计时项带的标签（顺序由任务自身决定）
  final List<Tag> tags;

  /// 按当前配置开始计时
  final VoidCallback onStart;

  /// 打开编辑
  final VoidCallback onEdit;

  /// 长按进入多选
  final VoidCallback onLongPress;

  /// 是否处于多选模式
  final bool selectionMode;

  /// 多选模式下是否已勾选
  final bool selected;

  /// 是否首次安装写入的示例内容
  final bool isSample;

  /// 多选模式下点卡片：切换勾选
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    final List<Color> gradient = palette.heroGradient;
    final String info = taskTimerSummary(copy, task.timerConfig);

    return MotionPress(
      child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: palette.shadow,
            blurRadius: 18,
            offset: const Offset(0, 8),
            spreadRadius: -6,
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradient,
            ),
            border: selected
                ? Border.all(color: scheme.onPrimary, width: 2)
                : null,
          ),
          child: InkWell(
            onTap: selectionMode ? onToggle : onEdit,
            onLongPress: selectionMode ? onToggle : onLongPress,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
              child: Row(
                children: <Widget>[
                  if (selectionMode) ...<Widget>[
                    Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 22,
                      color: Colors.white.withValues(
                        alpha: selected ? 1 : 0.62,
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                task.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 16.5,
                                  height: 1.3,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.2,
                                  color: Colors.white.withValues(alpha: 0.98),
                                ),
                              ),
                            ),
                            if (isSample) ...<Widget>[
                              const SizedBox(width: 8),
                              _SampleBadge(label: copy.sampleBadge),
                            ],
                          ],
                        ),
                        if (tags.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: <Widget>[
                              for (final Tag tag in tags)
                                _TagPill(tag: tag),
                            ],
                          ),
                        ],
                        const SizedBox(height: 5),
                        // 计时配置：用来「认出该点哪个」的那一行
                        Text(
                          info,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.2,
                            fontWeight: FontWeight.w500,
                            color: Colors.white.withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (!selectionMode)
                    _StartPill(label: copy.taskStartShort, onPressed: onStart),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
  }
}

/// 示例内容的小角标
class _SampleBadge extends StatelessWidget {
  const _SampleBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9,
          height: 1.2,
          fontWeight: FontWeight.w500,
          color: Colors.white.withValues(alpha: 0.88),
        ),
      ),
    );
  }
}

/// 卡片右侧的「开始」按钮
class _StartPill extends StatelessWidget {
  const _StartPill({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.42)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.play_arrow_rounded,
              size: 16,
              color: Colors.white.withValues(alpha: 0.95),
            ),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.1,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.95),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 卡片上的标签：只有一个小色点，不写名字。
///
/// 计时项的标签是「给自己看的小标记」，计划标签才是拿来做筛选和日历
/// 着色的主角。这里刻意压到只剩一个点，鼠标悬停 / 长按进编辑器才能看到
/// 全貌——存在感弱，但信息不丢。
class _TagPill extends StatelessWidget {
  const _TagPill({required this.tag});

  final Tag tag;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tag.name,
      child: Container(
        width: 7,
        height: 7,
        margin: const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(
          color: tag.displayColor,
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.5),
            width: 0.8,
          ),
        ),
      ),
    );
  }
}
