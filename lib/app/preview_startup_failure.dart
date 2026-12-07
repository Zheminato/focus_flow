import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Read-only fallback. Do not boot the planner against an empty replacement
/// profile, and do not expose a command that clears data.
class PreviewStartupFailure extends StatelessWidget {
  const PreviewStartupFailure({super.key, required this.diagnosticCode});

  final String diagnosticCode;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'FocusFlow · 数据恢复',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff426b9f)),
    ),
    home: Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.storage_outlined, size: 32),
                    const SizedBox(height: 12),
                    Text(
                      'FocusFlow 无法打开本地数据',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    const Text('软件没有清空数据库，也没有用新数据库替换原文件。'),
                    const SizedBox(height: 12),
                    const Text(
                      '先关闭软件，备份程序旁的整个隔离数据文件夹，再检查磁盘空间和文件访问权限。若问题仍在，请保留备份和下面的诊断码，不要删除原文件。',
                    ),
                    const SizedBox(height: 16),
                    SelectableText(diagnosticCode),
                    Builder(
                      builder: (context) => TextButton.icon(
                        icon: const Icon(Icons.copy_outlined),
                        label: const Text('复制诊断码'),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: diagnosticCode),
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('已复制诊断码')),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
