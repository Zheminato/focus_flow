import 'package:material_ui/material_ui.dart';

import 'desktop_window_lifecycle.dart';

class DesktopWindowLifecycleSettings extends StatefulWidget {
  const DesktopWindowLifecycleSettings({super.key});

  @override
  State<DesktopWindowLifecycleSettings> createState() =>
      _DesktopWindowLifecycleSettingsState();
}

class _DesktopWindowLifecycleSettingsState
    extends State<DesktopWindowLifecycleSettings> {
  bool? _closeToTray;
  bool _saving = false;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final current = await DesktopWindowLifecycle.closeToTrayEnabled();
      if (mounted) setState(() => _closeToTray = current);
    } catch (_) {
      if (mounted) setState(() => _error = true);
    }
  }

  Future<void> _update(bool requested) async {
    setState(() {
      _saving = true;
      _error = false;
    });
    bool accepted;
    try {
      accepted = await DesktopWindowLifecycle.saveCloseToTray(requested);
    } catch (_) {
      accepted = false;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (accepted) _closeToTray = requested;
      _error = !accepted;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const _PreviewLoginStartupToggle(),
      SwitchListTile(
        key: const ValueKey('r2-windows-close-to-tray'),
        title: const Text('关闭窗口时在后台运行'),
        subtitle: const Text('默认关闭。开启后可从托盘双击恢复，或右键选择「退出程序」。'),
        value: _closeToTray ?? false,
        onChanged: _closeToTray == null || _saving ? null : _update,
      ),
      if (_error)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Semantics(liveRegion: true, child: const Text('后台运行设置未能保存。')),
        ),
    ],
  );
}

class _PreviewLoginStartupToggle extends StatefulWidget {
  const _PreviewLoginStartupToggle();

  @override
  State<_PreviewLoginStartupToggle> createState() =>
      _PreviewLoginStartupToggleState();
}

class _PreviewLoginStartupToggleState
    extends State<_PreviewLoginStartupToggle> {
  PreviewLoginStartupState? _current;
  bool _busy = false;
  bool _updateFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final state = await DesktopWindowLifecycle.loginStartupStatus();
    if (mounted) setState(() => _current = state);
  }

  Future<void> _update(bool requested) async {
    setState(() {
      _busy = true;
      _updateFailed = false;
    });
    final state = await DesktopWindowLifecycle.saveLoginStartup(requested);
    final expected = requested
        ? PreviewLoginStartupState.enabled
        : PreviewLoginStartupState.disabled;
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (state != PreviewLoginStartupState.unavailable) _current = state;
      _updateFailed = state != expected;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = _current;
    final error = switch (state) {
      PreviewLoginStartupState.conflict => '同名启动项已被其他配置占用，未覆盖或删除。',
      PreviewLoginStartupState.unavailable =>
        '无法读取此副本的 Windows 启动项。请检查目录和系统权限。',
      _ when _updateFailed => '未能保存。请检查 Windows 启动项权限后重试。',
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          key: const ValueKey('r2-windows-login-startup'),
          title: const Text('登录 Windows 时启动此副本'),
          subtitle: const Text(
            '默认为关闭。开启会为当前用户添加启动项。系统仍可禁用它；移动或删除此体验版前，请先关闭此选项。',
          ),
          value: state == PreviewLoginStartupState.enabled,
          onChanged:
              !_busy &&
                  (state == PreviewLoginStartupState.enabled ||
                      state == PreviewLoginStartupState.disabled)
              ? _update
              : null,
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Semantics(liveRegion: true, child: Text(error)),
          ),
      ],
    );
  }
}
