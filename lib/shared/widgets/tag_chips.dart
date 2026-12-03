import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_palette.dart';
import '../models/tag.dart';

/// 标签多选胶囊：点一下切换选中，末尾的「＋」就地新建。
///
/// 计划编辑器与计时项编辑器共用一份实现，但各自传入自己那一套标签
/// （计划标签 / 计时标签互不相通，界面不混用）。
class TagChips extends StatelessWidget {
  const TagChips({
    super.key,
    required this.tags,
    required this.selected,
    required this.onToggle,
    required this.onCreate,
  });

  final List<Tag> tags;
  final List<String> selected;
  final ValueChanged<String> onToggle;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final Tag tag in tags)
          InkWell(
            onTap: () => onToggle(tag.id),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: selected.contains(tag.id)
                    ? tag.displayColor.withValues(alpha: 0.18)
                    : palette.cardSubtle,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: selected.contains(tag.id)
                      ? tag.displayColor.withValues(alpha: 0.6)
                      : Colors.transparent,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: tag.displayColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    tag.name,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.2,
                      fontWeight: selected.contains(tag.id)
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: palette.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        InkWell(
          onTap: onCreate,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: palette.border),
            ),
            child: Icon(
              Icons.add_rounded,
              size: 13,
              color: palette.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
