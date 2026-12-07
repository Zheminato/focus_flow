import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';

/// 「添加计划」入口：留白较多的虚线感卡片。
class AddPlanCard extends StatelessWidget {
  const AddPlanCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppCopy copy = CopyScope.of(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: palette.border, width: 1.2),
          color: palette.card.withValues(alpha: 0.45),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.add_rounded, size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            Text(
              copy.plansAddEntry,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: scheme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
