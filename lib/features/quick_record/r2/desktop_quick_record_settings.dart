import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'desktop_quick_record.dart';

/// Shown only where the R2 Win32 quick record bridge is available.
class DesktopQuickRecordSettings extends StatefulWidget {
  const DesktopQuickRecordSettings({super.key});

  @override
  State<DesktopQuickRecordSettings> createState() =>
      _DesktopQuickRecordSettingsState();
}

class _DesktopQuickRecordSettingsState
    extends State<DesktopQuickRecordSettings> {
  DesktopQuickRecordShortcut? _shortcut;
  String? _feedback;
  bool _pending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final current = await DesktopQuickRecordShortcut.read();
      if (mounted) {
        setState(() {
          _shortcut = current;
          if (current.enabled &&
              DesktopQuickRecord.startupBindingAccepted == false) {
            _feedback = '启动时未能注册该快捷键，可能已被占用。';
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _feedback = '无法读取本地快捷键设置。');
    }
  }

  Future<void> _apply(DesktopQuickRecordShortcut candidate) async {
    if (_pending) return;
    setState(() {
      _pending = true;
      _feedback = null;
    });
    QuickRecordConfigResult outcome;
    try {
      outcome = await DesktopQuickRecord.saveShortcut(candidate);
    } catch (_) {
      outcome = QuickRecordConfigResult.storageError;
    }
    if (!mounted) return;
    setState(() {
      _pending = false;
      if (outcome == QuickRecordConfigResult.applied) _shortcut = candidate;
      _feedback = switch (outcome) {
        QuickRecordConfigResult.applied =>
          candidate.enabled ? '快捷记录已设为 ${candidate.label}。' : '已停用全局快捷记录。',
        QuickRecordConfigResult.unavailable => '该组合键不可用或已被占用，原设置未变。',
        QuickRecordConfigResult.storageError => '保存失败，原设置未变。',
      };
    });
  }

  Future<void> _capture(DesktopQuickRecordShortcut old) async {
    final result = await showDialog<DesktopQuickRecordShortcut>(
      context: context,
      builder: (context) => const _CaptureShortcut(),
    );
    if (!mounted || result == null) return;
    await _apply(result.copyWith(enabled: old.enabled));
  }

  @override
  Widget build(BuildContext context) {
    final config = _shortcut;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          title: const Text('全局快捷记录'),
          subtitle: Text(
            config == null ? '读取快捷键设置…' : '${config.label} · 不唤醒主窗口',
          ),
          value: config?.enabled ?? false,
          onChanged: config == null || _pending
              ? null
              : (enabled) => _apply(config.copyWith(enabled: enabled)),
        ),
        if (config != null)
          OutlinedButton.icon(
            onPressed: _pending ? null : () => _capture(config),
            icon: const Icon(Icons.keyboard_outlined),
            label: const Text('更改快捷键'),
          ),
        if (_feedback case final text?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(liveRegion: true, child: Text(text)),
          ),
      ],
    );
  }
}

class _CaptureShortcut extends StatefulWidget {
  const _CaptureShortcut();

  @override
  State<_CaptureShortcut> createState() => _CaptureShortcutState();
}

class _CaptureShortcutState extends State<_CaptureShortcut> {
  DesktopQuickRecordShortcut? _chosen;

  static final _functionKeys = [
    LogicalKeyboardKey.f1,
    LogicalKeyboardKey.f2,
    LogicalKeyboardKey.f3,
    LogicalKeyboardKey.f4,
    LogicalKeyboardKey.f5,
    LogicalKeyboardKey.f6,
    LogicalKeyboardKey.f7,
    LogicalKeyboardKey.f8,
    LogicalKeyboardKey.f9,
    LogicalKeyboardKey.f10,
    LogicalKeyboardKey.f11,
    LogicalKeyboardKey.f12,
  ];

  KeyEventResult _captureKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey == LogicalKeyboardKey.escape ||
        event.logicalKey == LogicalKeyboardKey.tab ||
        event.logicalKey == LogicalKeyboardKey.enter) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    var modifiers = 0;
    if (keyboard.isAltPressed) modifiers |= DesktopQuickRecordShortcut.alt;
    if (keyboard.isControlPressed)
      modifiers |= DesktopQuickRecordShortcut.control;
    if (keyboard.isShiftPressed) modifiers |= DesktopQuickRecordShortcut.shift;
    final fIndex = _functionKeys.indexOf(event.logicalKey);
    final label = event.logicalKey.keyLabel.toUpperCase();
    final key = fIndex >= 0
        ? 0x70 + fIndex
        : label.length == 1
        ? label.codeUnitAt(0)
        : null;
    if (key != null && !keyboard.isMetaPressed) {
      final guess = DesktopQuickRecordShortcut(modifiers: modifiers, key: key);
      if (guess.isValid) setState(() => _chosen = guess);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: _captureKey,
    child: AlertDialog(
      title: const Text('设置全局快捷键'),
      content: Text(_chosen?.label ?? '按 Ctrl 或 Alt，再按字母、数字或 F1–F12。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _chosen == null
              ? null
              : () => Navigator.pop(context, _chosen),
          child: const Text('保存'),
        ),
      ],
    ),
  );
}
