import 'package:material_ui/material_ui.dart';

import '../../app/copy/app_copy.dart';
import '../../app/copy/copy_provider.dart';
import '../../app/theme/app_palette.dart';

/// 长按进入多选后出现在列表顶部的操作条。
///
/// 计时页与计时集页共用同一种交互：长按任意一张卡开始勾选，
/// 顶部换成「已选 N 项 · 取消 · 删除」，删完自动退出多选。
/// 这里只负责显示与回调，删除确认、数据操作都由调用方处理。
class SelectionBar extends StatelessWidget {
  const SelectionBar({
    super.key,
    required this.countLabel,
    required this.onDelete,
    required this.onCancel,
  });

  /// 左侧的「已选 3 项」，由调用方按自己的文案体系给
  final String countLabel;

  final VoidCallback onDelete;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.check_circle_outline_rounded,
            size: 17,
            color: scheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              countLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: palette.textPrimary,
              ),
            ),
          ),
          TextButton(
            onPressed: onCancel,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 34),
              textStyle: const TextStyle(fontSize: 12.5),
              foregroundColor: palette.textSecondary,
            ),
            child: Text(copy.cancel),
          ),
          const SizedBox(width: 2),
          FilledButton.icon(
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline_rounded, size: 16),
            label: Text(copy.delete),
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              textStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
