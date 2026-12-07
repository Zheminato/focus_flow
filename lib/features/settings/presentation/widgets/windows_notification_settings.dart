import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';

/// Shows the OS boundary, without treating launch success as permission status.
class WindowsNotificationSettings extends StatefulWidget {
  const WindowsNotificationSettings({super.key});

  @override
  State<WindowsNotificationSettings> createState() =>
      _WindowsNotificationSettingsState();
}

class _WindowsNotificationSettingsState
    extends State<WindowsNotificationSettings> {
  static const _channel = MethodChannel('focus_flow/plan_notice');
  bool _opening = false;
  bool _openFailed = false;

  Future<void> _openSettings() async {
    setState(() {
      _opening = true;
      _openFailed = false;
    });
    bool opened = false;
    try {
      opened = await _channel.invokeMethod<bool>('openSystemSettings') ?? false;
    } on PlatformException {
      // Settings can be unavailable on managed or restricted devices.
    } on MissingPluginException {
      // Keep the manual fallback available without the native integration.
    }
    if (!mounted) return;
    setState(() {
      _opening = false;
      _openFailed = !opened;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final description = theme.bodySmall?.copyWith(
      color: AppPalette.of(context).textSecondary,
      height: 1.5,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Windows 系统通知', style: theme.titleSmall),
        const SizedBox(height: 6),
        Text(
          '在 FocusFlow 中设置计划和倒数日的提醒规则。在 Windows 中管理通知和勿扰模式。',
          style: description,
        ),
        const SizedBox(height: 4),
        Text('FocusFlow 运行时（包括托盘后台）才能发送提醒；完全退出后不发送。', style: description),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _opening ? null : _openSettings,
          icon: const Icon(Icons.open_in_new, size: 16),
          label: const Text('打开 Windows 通知设置'),
        ),
        if (_openFailed) ...[
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              '无法打开系统设置。请手动前往「Windows 设置 → 系统 → 通知」。',
              style: theme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        ],
      ],
    );
  }
}