import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/theme_toggle_button.dart';
import '../../../settings/presentation/widgets/settings_button.dart';

/// 首页顶部：问候语 + 今天日期 + 主题切换 + 设置入口。
///
/// V0.5.0 起统计入口挪到了「计时」页：统计属于计时，不属于首页计划。
class GreetingHeader extends StatelessWidget {
  const GreetingHeader({super.key, this.compact = false});

  /// 宽屏（平板）下把问候语收小：`displaySmall` 在平板上会顶成两行大字，
  /// 把首屏上半截全占了，看起来像把手机界面直接放大。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final AppCopy copy = CopyScope.of(context);
    final DateTime now = DateTime.now();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                // 文案里的换行是给手机排两行用的；平板上字号收小后，
                // 再断成两行反而把首屏顶得又高又空，这里并成一行。
                compact
                    ? copy.greeting(now.hour).replaceAll('\n', '')
                    : copy.greeting(now.hour),
                style: compact
                    ? textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      )
                    : textTheme.displaySmall,
              ),
              const SizedBox(height: 8),
              Text(
                DateLabels.monthDayWithWeekday(now),
                style: textTheme.bodyMedium?.copyWith(
                  color: palette.textSecondary,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
        const ThemeToggleButton(),
        const SizedBox(width: 6),
        if (Theme.of(context).platform != TargetPlatform.windows)
          const SettingsButton(),
      ],
    );
  }
}
