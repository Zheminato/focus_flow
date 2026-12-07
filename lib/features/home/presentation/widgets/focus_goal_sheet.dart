import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/state/app_state.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/utils/date_labels.dart';

/// 修改「今日专注目标」的弹层。
///
/// 目标只影响首页那张概览卡上的进度条，不参与任何统计口径：
/// 统计里的时长永远是真实计时累加出来的，目标只是给自己定的一根线。
class FocusGoalSheet extends StatefulWidget {
  const FocusGoalSheet({
    super.key,
    required this.initialMinutes,
    required this.onSubmit,
  });

  final int initialMinutes;
  final ValueChanged<int> onSubmit;

  @override
  State<FocusGoalSheet> createState() => _FocusGoalSheetState();
}

class _FocusGoalSheetState extends State<FocusGoalSheet> {
  late int _value = widget.initialMinutes;

  /// 快捷选项（分钟）
  static const List<int> _presets = <int>[30, 60, 90, 120, 180, 240];

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              copy.homeFocusGoalEditTitle,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              copy.homeFocusGoalHint(
                AppState.minFocusGoalMinutes,
                AppState.maxFocusGoalMinutes,
              ),
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: palette.textTertiary,
              ),
            ),
            const SizedBox(height: 18),
            Center(
              child: Text(
                DateLabels.duration(_value),
                style: TextStyle(
                  fontSize: 30,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.8,
                  color: scheme.primary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Slider(
              value: _value.toDouble(),
              min: AppState.minFocusGoalMinutes.toDouble(),
              max: AppState.maxFocusGoalMinutes.toDouble(),
              divisions:
                  (AppState.maxFocusGoalMinutes -
                      AppState.minFocusGoalMinutes) ~/
                  15,
              label: DateLabels.duration(_value),
              onChanged: (double value) =>
                  setState(() => _value = (value / 15).round() * 15),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final int preset in _presets)
                  GestureDetector(
                    onTap: () => setState(() => _value = preset),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: _value == preset
                            ? scheme.primary.withValues(alpha: 0.12)
                            : palette.cardSubtle,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        DateLabels.duration(preset),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.3,
                          fontWeight: _value == preset
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: _value == preset
                              ? scheme.primary
                              : palette.textSecondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  widget.onSubmit(_value);
                  Navigator.of(context).pop();
                },
                child: Text(copy.taskEditSubmit),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 打开目标设置弹层
Future<void> showFocusGoalSheet(
  BuildContext context, {
  required int initialMinutes,
  required ValueChanged<int> onSubmit,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext context) =>
        FocusGoalSheet(initialMinutes: initialMinutes, onSubmit: onSubmit),
  );
}
