import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../statistics_page.dart';

/// 计时页右上角的统计入口。
///
/// 统计属于「计时」这条线（数据全部来自计时产生的专注记录），
/// 因此入口放在计时页，不再挂在首页。
class StatsEntryButton extends StatelessWidget {
  const StatsEntryButton({super.key, this.showLabel = false});

  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);

    if (showLabel) {
      return TextButton.icon(
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const StatisticsPage())),
        icon: const Icon(Icons.insights_rounded, size: 17),
        label: const Text('统计分析'),
      );
    }

    return Semantics(
      button: true,
      label: copy.statsEntryTooltip,
      child: Tooltip(
        message: copy.statsEntryTooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (BuildContext context) => const StatisticsPage(),
            ),
          ),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: palette.card,
              shape: BoxShape.circle,
              border: Border.all(color: palette.border),
            ),
            child: Icon(
              Icons.insights_rounded,
              size: 19,
              color: palette.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
