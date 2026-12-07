import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_theme.dart';

/// Mirrors the selected app name and theme onto the real Windows caption.
/// No caption hit testing, system buttons, or window styles are changed.
class DesktopCaptionSync extends StatefulWidget {
  const DesktopCaptionSync({
    super.key,
    required this.title,
    required this.brightness,
    this.playful = false,
    required this.child,
  });

  static const channel = MethodChannel('focus_flow/desktop_caption');
  final String title;
  final Brightness brightness;
  final bool playful;
  final Widget child;

  @override
  State<DesktopCaptionSync> createState() => _DesktopCaptionSyncState();
}

class _DesktopCaptionSyncState extends State<DesktopCaptionSync> {
  ({String title, bool dark, int background, int foreground, bool playful})?
  _desired;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant DesktopCaptionSync oldWidget) {
    super.didUpdateWidget(oldWidget);
    _refresh();
  }

  void _refresh() {
    final brightness = widget.brightness;
    final colors = AppTheme.desktopCaptionColors(brightness);
    final appearance = (
      title: widget.title,
      dark: brightness == Brightness.dark,
      playful: widget.playful,
      background: colors.background.toARGB32() & 0xffffff,
      foreground: colors.foreground.toARGB32() & 0xffffff,
    );
    if (_desired == appearance) return;
    _desired = appearance;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _desired == appearance) {
        unawaited(_send(appearance));
      }
    });
  }

  Future<void> _send(
    ({String title, bool dark, int background, int foreground, bool playful})
    appearance,
  ) async {
    try {
      await DesktopCaptionSync.channel.invokeMethod<void>('setAppearance', {
        'title': appearance.title,
        'dark': appearance.dark,
        'playful': appearance.playful,
        'background': appearance.background,
        'foreground': appearance.foreground,
      });
    } on PlatformException {
      // The existing Win32 title remains available if optional styling fails.
    } on MissingPluginException {
      // older runners and widget tests may not register the optional bridge
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
