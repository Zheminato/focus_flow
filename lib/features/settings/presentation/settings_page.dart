import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import '../../plans/r2/intake/smart_intake_settings.dart';

import '../../../app/branding/app_branding.dart';
import '../../../app/branding/launcher_brand.dart';
import '../../../app/copy/app_copy.dart';
import '../../../app/copy/app_copy_style.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/r2_preview_profile.dart';
import '../../quick_record/r2/desktop_quick_record_settings.dart';
import '../../quick_record/r2/desktop_window_lifecycle_settings.dart';
import '../../reminders/r2/reminder_defaults_settings.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/state/theme_controller.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/theme_preset.dart';
import '../../../features/timer/application/timer_controller.dart';
import '../../../features/timer/application/timer_scope.dart';
import '../../../shared/utils/feedback.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/brand_mark.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/round_back_button.dart';
import 'about_page.dart';
import 'widgets/data_sync_section.dart';
import 'widgets/notification_section.dart';
import 'widgets/theme_color_sheet.dart';
import 'widgets/windows_notification_settings.dart';
import 'widgets/windows_mcp_settings.dart';
import '../../mcp/local_mcp_settings.dart';

/// 设置页：品牌信息、表达风格、主题、关于。
///
/// 表达风格是 V0.2.0 的核心能力：切换后立即生效并写入本地偏好，
/// 不影响待办数据、计时状态和主题设置。
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  /// 切换文案风格并给出反馈。
  ///
  /// 除了应用内文案，还要把 Android 桌面入口（名称 + 图标）一起换掉：
  /// 两套 alias 二选一，切换失败只提示、不阻断（应用内已经变了）。
  static Future<void> selectStyle(
    BuildContext context,
    AppCopyStyle style, {
    LauncherBrandService? launcher,
  }) async {
    final CopyController controller = CopyScope.controllerOf(context);
    if (controller.style == style) {
      return;
    }
    final bool saved = await controller.setStyle(style);
    if (defaultTargetPlatform == TargetPlatform.windows) {
      if (!context.mounted) return;
      final copy = controller.copy;
      final changed = copy.styleChangedToast(style);
      showAppToast(
        context,
        saved
            ? '$changed 程序文件和现有快捷方式的图标不变。'
            : '${copy.errorStorageUnavailable}已切换为${copy.styleName(style)}',
      );
      return;
    }
    final bool launcherOk = await (launcher ?? LauncherBrandService()).apply(
      LauncherBrand.forStyle(style),
    );
    if (!context.mounted) {
      return;
    }
    final AppCopy copy = controller.copy;
    if (!launcherOk) {
      showAppToast(context, copy.settingsStyleLauncherFailed);
      return;
    }
    if (saved) {
      final changed = copy.styleChangedToast(style);
      showAppToast(
        context,
        '$changed ${copy.settingsStyleLauncherDelay}',
      );
    } else {
      // 存储失败时保留准确的技术说明，不做玩笑化改写
      showAppToast(
        context,
        '${copy.errorStorageUnavailable}已切换为${copy.styleName(style)}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final bool desktop = defaultTargetPlatform == TargetPlatform.windows;
    final inset = desktop
        ? R2DesktopMetrics.pagePadding
        : AppDimens.pagePadding;

    return Scaffold(
      body: AppPage(
        padding: EdgeInsets.fromLTRB(inset, desktop ? 16 : 8, inset, 40),
        children: <Widget>[
          const Align(
            alignment: Alignment.centerLeft,
            child: RoundBackButton(),
          ),
          const SizedBox(height: 16),
          PageHeader(
            title: copy.settingsTitle,
            subtitle: copy.settingsSubtitle,
          ),
          const SizedBox(height: 22),
          // 平板横屏分两栏：左边是「看起来怎样」，右边是「怎么跑、数据放哪」。
          // 一列铺满会让每个开关都横跨一整屏，反而不好点。
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final bool wide = constraints.maxWidth >= 900;
              final Widget appearance = _appearanceColumn(context, copy);
              final Widget behavior = _behaviorColumn(context, copy);
              if (!wide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    appearance,
                    const SizedBox(height: 26),
                    behavior,
                  ],
                );
              }
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(child: appearance),
                      const SizedBox(width: 28),
                      Expanded(child: behavior),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  /// 外观：品牌、表达风格、主题模式与配色。
  Widget _appearanceColumn(BuildContext context, AppCopy copy) {
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _BrandCard(copy: copy),
        const SizedBox(height: 26),
        SectionHeader(title: copy.settingsStyleSection),
        const SizedBox(height: 6),
        Text(
          copy.settingsStyleQuestion,
          style: textTheme.bodySmall?.copyWith(color: palette.textSecondary),
        ),
        const SizedBox(height: 4),
        Text(
          defaultTargetPlatform == TargetPlatform.windows
              ? '只改变应用的名称和表达风格，不影响数据或操作。'
              : copy.settingsStyleLauncherNote,
          style: textTheme.bodySmall?.copyWith(
            color: palette.textTertiary,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 12),
        for (final AppCopyStyle style in AppCopyStyle.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _CopyStyleCard(
              style: style,
              selected: CopyScope.controllerOf(context).style == style,
              onTap: () => selectStyle(context, style),
            ),
          ),
        const SizedBox(height: 16),
        SectionHeader(title: copy.settingsThemeSection),
        const SizedBox(height: 10),
        _ThemeOptions(copy: copy),
        const SizedBox(height: 20),
        SectionHeader(title: copy.settingsThemePresetSection),
        const SizedBox(height: 10),
        const _ThemePresets(),
      ],
    );
  }

  /// 计时、数据与同步、帮助、关于。
  Widget _behaviorColumn(BuildContext context, AppCopy copy) {
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SectionHeader(title: copy.settingsTimerSection),
        const SizedBox(height: 10),
        if (defaultTargetPlatform == TargetPlatform.windows)
          AppCard(
            padding: const EdgeInsets.all(16),
            showShadow: false,
            child: Text(
              '计时在主窗口与迷你窗同步。',
              style: textTheme.bodyMedium?.copyWith(
                color: palette.textSecondary,
              ),
            ),
          )
        else ...<Widget>[
          const NotificationSection(),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            showShadow: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(copy.settingsWidgetSection, style: textTheme.titleSmall),
                const SizedBox(height: 5),
                Text(
                  copy.settingsWidgetHint,
                  style: textTheme.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (hasWindowsR2) ...[
          const SizedBox(height: 20),
          const SectionHeader(title: '提醒与后台'),
          const SizedBox(height: 10),
          const AppCard(
            showShadow: false,
            padding: EdgeInsets.all(16),
            child: WindowsNotificationSettings(),
          ),
          const SizedBox(height: 10),
          const AppCard(
            showShadow: false,
            padding: EdgeInsets.all(12),
            child: DesktopWindowLifecycleSettings(),
          ),
          const SizedBox(height: 10),
          const AppCard(
            showShadow: false,
            padding: EdgeInsets.all(12),
            child: R2ReminderDefaultsSettings(),
          ),
          const AppCard(
            showShadow: false,
            padding: EdgeInsets.all(12),
            child: R2SmartIntakeSettings(),
          ),
        ],
        if (hasWindowsR2) ...[
          const SizedBox(height: 26),
          const SectionHeader(title: '快捷键'),
          const SizedBox(height: 10),
          const AppCard(
            showShadow: false,
            padding: EdgeInsets.all(12),
            child: DesktopQuickRecordSettings(),
          ),
        ],
        if (hasWindowsR2 && LocalMcpScope.maybeOf(context) != null) ...[
          const SizedBox(height: 26),
          const WindowsMcpSettings(),
        ],
        const SizedBox(height: 26),
        const _DataSection(),
        const SizedBox(height: 26),
        SectionHeader(title: copy.settingsHelpSection),
        const SizedBox(height: 10),
        _HelpCard(copy: copy),
        const SizedBox(height: 26),
        SectionHeader(title: copy.settingsAboutSection),
        const SizedBox(height: 10),
        AppCard(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          showShadow: false,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (BuildContext context) => const AboutPage(),
            ),
          ),
          child: Row(
            children: <Widget>[
              const BrandMark(size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(copy.aboutTitle, style: textTheme.titleSmall),
                    const SizedBox(height: 3),
                    Text(
                      copy.aboutEntrySubtitle,
                      style: textTheme.bodySmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: palette.textTertiary,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 数据与同步：云端同步入口、本地导出 / 导入、删除当前数据。
///
/// 单独一层包住是为了在 `build` 里拿到计时控制器：导出时要把正在跑的这次
/// 冻成暂停态带走，导入 / 清除之后要把它换成备份里的状态。
class _DataSection extends StatelessWidget {
  const _DataSection();

  @override
  Widget build(BuildContext context) {
    final TimerController? timer = TimerScope.maybeOf(context);
    return DataSyncSection(
      activeTimerSnapshot: () => timer?.exportPausedSnapshot(),
      onTimerRestored: timer == null
          ? null
          : (Map<String, Object?>? snapshot) =>
                timer.restoreFromSnapshot(snapshot),
    );
  }
}

/// 帮助：把计时页的首次引导叫回来看一遍。
class _HelpCard extends StatelessWidget {
  const _HelpCard({required this.copy});

  final AppCopy copy;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppState state = AppScope.of(context);

    return AppCard(
      padding: EdgeInsets.zero,
      showShadow: false,
      onTap: () {
        state.reopenGuide();
        showAppToast(context, copy.guideReopenToast);
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.tips_and_updates_outlined,
              size: 18,
              color: palette.textSecondary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    copy.guideReopen,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.3,
                      fontWeight: FontWeight.w500,
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    copy.guideReopenSubtitle,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.4,
                      color: palette.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: palette.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

/// 品牌卡片：Logo + 中英文名 + Slogan。
class _BrandCard extends StatelessWidget {
  const _BrandCard({required this.copy});

  final AppCopy copy;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final LauncherBrand brand = LauncherBrand.forStyle(
      CopyScope.controllerOf(context).style,
    );

    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      showBorder: false,
      child: Row(
        children: <Widget>[
          BrandMark(
            size: 62,
            background: scheme.primary.withValues(alpha: 0.1),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  brand.launcherName,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${copy.appNameEn} · v${AppBranding.version}',
                  style: textTheme.labelSmall?.copyWith(
                    color: palette.textTertiary,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 单个文案风格选项：名称 + 说明 + 一句示例预览。
class _CopyStyleCard extends StatelessWidget {
  const _CopyStyleCard({
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final AppCopyStyle style;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppDimens.smallRadius + 2),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary.withValues(alpha: 0.07)
              : palette.card,
          borderRadius: BorderRadius.circular(AppDimens.smallRadius + 2),
          border: Border.all(
            color: selected
                ? scheme.primary.withValues(alpha: 0.55)
                : palette.border,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  copy.styleName(style),
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                if (selected)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '使用中',
                      style: TextStyle(
                        fontSize: 9.5,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                const Spacer(),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked,
                  size: 19,
                  color: selected ? scheme.primary : palette.textTertiary,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              copy.styleDescription(style),
              style: textTheme.bodySmall?.copyWith(
                color: palette.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Icon(
                  Icons.phone_android_rounded,
                  size: 13,
                  color: palette.textTertiary,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    copy.settingsStyleLauncherName(
                      LauncherBrand.forStyle(style).launcherName,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      color: palette.textTertiary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: palette.cardSubtle,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.format_quote_rounded,
                    size: 14,
                    color: palette.textTertiary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      copy.stylePreview(style),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.3,
                        color: palette.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 主题三选一：浅色 / 深色 / 跟随系统。
class _ThemeOptions extends StatelessWidget {
  const _ThemeOptions({required this.copy});

  final AppCopy copy;

  @override
  Widget build(BuildContext context) {
    final ThemeController controller = ThemeScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    final List<_ThemeOption> options = <_ThemeOption>[
      _ThemeOption(
        mode: ThemeMode.light,
        label: copy.settingsThemeLight,
        icon: Icons.light_mode_outlined,
      ),
      _ThemeOption(
        mode: ThemeMode.dark,
        label: copy.settingsThemeDark,
        icon: Icons.dark_mode_outlined,
      ),
      _ThemeOption(
        mode: ThemeMode.system,
        label: copy.settingsThemeSystem,
        icon: Icons.brightness_auto_rounded,
      ),
    ];

    return AppCard(
      padding: EdgeInsets.zero,
      showShadow: false,
      child: Column(
        children: <Widget>[
          for (int i = 0; i < options.length; i++) ...<Widget>[
            if (i > 0) Divider(height: 1, thickness: 1, color: palette.border),
            InkWell(
              onTap: () => controller.setMode(options[i].mode),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      options[i].icon,
                      size: 18,
                      color: palette.textSecondary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        options[i].label,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.3,
                          fontWeight: FontWeight.w500,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                    if (controller.mode == options[i].mode)
                      Icon(
                        Icons.check_circle_rounded,
                        size: 18,
                        color: scheme.primary,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ThemeOption {
  const _ThemeOption({
    required this.mode,
    required this.label,
    required this.icon,
  });

  final ThemeMode mode;
  final String label;
  final IconData icon;
}

/// 主题配色：6 个预设 + 自定义主色。
class _ThemePresets extends StatelessWidget {
  const _ThemePresets();

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final ThemeController controller = ThemeScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    final List<ThemePreset> presets = ThemePreset.values;

    return AppCard(
      showShadow: false,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        children: <Widget>[
          for (int row = 0; row < 2; row++) ...<Widget>[
            if (row > 0) const SizedBox(height: 12),
            Row(
              children: <Widget>[
                for (
                  int i = row * 3;
                  i < row * 3 + 3 && i < presets.length;
                  i++
                )
                  Expanded(
                    child: _PresetChip(
                      label: copy.themePresetName(presets[i]),
                      color: presets[i].seed,
                      selected:
                          !controller.useCustom &&
                          controller.preset == presets[i],
                      onTap: () => controller.setPreset(presets[i]),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Divider(height: 1, color: palette.border),
          const SizedBox(height: 10),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => showThemeColorSheet(
              context,
              initialColor: controller.customColor ?? controller.seedColor,
              onSubmit: (Color color) {
                controller.setCustomColor(color);
                showAppToast(context, copy.settingsThemeAppliedToast);
              },
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      gradient: const SweepGradient(
                        colors: <Color>[
                          Color(0xFFE38C7A),
                          Color(0xFFD9B96B),
                          Color(0xFF8FBF8A),
                          Color(0xFF7FAFD0),
                          Color(0xFF9A8DB8),
                          Color(0xFFE38C7A),
                        ],
                      ),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: controller.useCustom
                            ? scheme.primary
                            : palette.border,
                        width: controller.useCustom ? 2 : 1,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      copy.settingsThemeCustom,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  if (controller.useCustom)
                    Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: scheme.primary,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 单个配色预设：色点 + 名称
class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: <Widget>[
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? scheme.primary : Colors.transparent,
                  width: 2,
                ),
              ),
              child: selected
                  ? const Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: Colors.white,
                    )
                  : null,
            ),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.2,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? scheme.primary : palette.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
