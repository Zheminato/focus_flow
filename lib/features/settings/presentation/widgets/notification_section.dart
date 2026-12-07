import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../features/timer/application/surface_scope.dart';
import '../../../../shared/widgets/app_card.dart';

/// 通知权限状态与系统设置入口。权限只在这里或首次计时时按需请求。
class NotificationSection extends StatefulWidget {
  const NotificationSection({super.key});

  @override
  State<NotificationSection> createState() => _NotificationSectionState();
}

class _NotificationSectionState extends State<NotificationSection> {
  bool _loading = true;
  bool _enabled = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final sync = SurfaceScope.maybeOf(context);
    if (sync == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    await sync.refreshPermission();
    if (!mounted) return;
    setState(() {
      _enabled = sync.notificationsEnabled;
      _loading = false;
    });
  }

  Future<void> _request() async {
    final sync = SurfaceScope.maybeOf(context);
    if (sync == null) return;
    setState(() => _loading = true);
    await sync.requestPermission();
    if (!mounted) return;
    setState(() {
      _enabled = sync.notificationsEnabled;
      _loading = false;
    });
  }

  Future<void> _openSettings() async {
    await SurfaceScope.maybeOf(context)?.channel.openSettings();
  }

  @override
  Widget build(BuildContext context) {
    final copy = CopyScope.of(context);
    final palette = AppPalette.of(context);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      showShadow: false,
      child: Row(
        children: <Widget>[
          Icon(Icons.notifications_none_rounded, color: palette.textSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(copy.settingsNotificationTitle, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  _loading
                      ? copy.settingsNotificationHint
                      : _enabled
                      ? copy.settingsNotificationOn
                      : copy.settingsNotificationOff,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: palette.textTertiary),
                ),
                const SizedBox(height: 4),
                Text(
                  copy.settingsNotificationHint,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: palette.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: _loading ? null : _enabled ? _openSettings : _request,
            child: Text(_enabled ? copy.settingsNotificationAction : copy.notifPermissionAllow),
          ),
        ],
      ),
    );
  }
}
