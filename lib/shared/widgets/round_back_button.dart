import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_palette.dart';

/// 圆形返回按钮，与主题切换按钮保持同一套视觉语言。
class RoundBackButton extends StatelessWidget {
  const RoundBackButton({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    return Tooltip(
      message: '返回',
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap ?? () => Navigator.of(context).maybePop(),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: palette.card,
            shape: BoxShape.circle,
            border: Border.all(color: palette.border),
          ),
          child: Icon(
            Icons.arrow_back_rounded,
            size: 20,
            color: palette.textSecondary,
          ),
        ),
      ),
    );
  }
}
