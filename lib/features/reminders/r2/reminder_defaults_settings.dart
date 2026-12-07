import 'package:material_ui/material_ui.dart';

import 'reminder_defaults.dart';

class R2ReminderDefaultsSettings extends StatefulWidget {
  const R2ReminderDefaultsSettings({super.key});

  @override
  State<R2ReminderDefaultsSettings> createState() =>
      _R2ReminderDefaultsSettingsState();
}

class _R2ReminderDefaultsSettingsState
    extends State<R2ReminderDefaultsSettings> {
  static const _presets = [0, 5, 15, 30, 60, 1440];
  static const _disabledChoice = -1, _customChoice = -2;
  bool _loading = true, _error = false;
  int? _minutes;
  String _label(int minutes) => switch (minutes) {
    0 => '安排时刻',
    1440 => '安排前 1 天',
    _ => '安排前 $minutes 分钟',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final current = await R2ReminderDefaults.read();
    if (!mounted) return;
    setState(() {
      _minutes = current;
      _loading = false;
    });
  }

  Future<int?> _custom() async {
    var value = _minutes ?? 15;
    var valid = true;
    return showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('自定义默认提前时间'),
          content: TextFormField(
            initialValue: '$value',
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: '提前分钟数',
              errorText: valid ? null : '请输入 0–525600 的整数',
            ),
            onChanged: (text) => refresh(() {
              final candidate = int.tryParse(text);
              valid = candidate != null && R2ReminderDefaults.valid(candidate);
              if (valid) value = candidate!;
            }),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: valid
                  ? () => Navigator.pop(dialogContext, value)
                  : null,
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _change(int choice) async {
    int? result = choice == _disabledChoice ? null : choice;
    if (choice == _customChoice) {
      result = await _custom();
      if (!mounted || result == null) return;
    }
    setState(() {
      _loading = true;
      _error = false;
    });
    final saved = await R2ReminderDefaults.write(result);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = !saved;
      if (saved) _minutes = result;
    });
  }

  @override
  Widget build(BuildContext context) => ListTile(
    title: const Text('新计划的默认提醒'),
    subtitle: Text(_error ? '无法保存。' : '未指定提醒时使用，可在新建计划中移除。'),
    trailing: PopupMenuButton<int>(
      enabled: !_loading,
      onSelected: _change,
      tooltip: '设置默认提醒',
      itemBuilder: (_) => [
        const PopupMenuItem(value: _disabledChoice, child: Text('不提醒')),
        for (final minutes in _presets)
          PopupMenuItem(value: minutes, child: Text(_label(minutes))),
        const PopupMenuItem(value: _customChoice, child: Text('自定义提前时间')),
      ],
      child: Text(
        _loading
            ? '读取…'
            : _minutes == null
            ? '不提醒'
            : _label(_minutes!),
      ),
    ),
  );
}
