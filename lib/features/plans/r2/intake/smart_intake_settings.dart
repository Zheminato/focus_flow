import 'package:material_ui/material_ui.dart';

import 'smart_intake_preference.dart';

class R2SmartIntakeSettings extends StatefulWidget {
  const R2SmartIntakeSettings({super.key});

  @override
  State<R2SmartIntakeSettings> createState() => _R2SmartIntakeSettingsState();
}

class _R2SmartIntakeSettingsState extends State<R2SmartIntakeSettings> {
  bool? _value;
  bool _saving = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final value = await R2SmartIntakePreference.read();
    if (mounted) setState(() => _value = value);
  }

  Future<void> _change(bool value) async {
    setState(() {
      _saving = true;
      _failed = false;
    });
    final saved = await R2SmartIntakePreference.write(value);
    if (!mounted) return;
    setState(() {
      if (saved) _value = value;
      _failed = !saved;
      _saving = false;
    });
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    title: const Text('默认使用智能录入'),
    subtitle: Text(_failed ? '未能保存，请重试。' : '关闭后，新建计划默认打开手动配置，仍可单次切换。'),
    value: _value ?? true,
    onChanged: _value == null || _saving ? null : _change,
  );
}
