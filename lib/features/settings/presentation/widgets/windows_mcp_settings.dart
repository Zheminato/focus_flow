import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../shared/utils/feedback.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/page_header.dart';
import '../../../mcp/local_mcp_settings.dart';

class WindowsMcpSettings extends StatelessWidget {
  const WindowsMcpSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = LocalMcpScope.maybeOf(context);
    if (controller == null) return const SizedBox.shrink();
    final palette = AppPalette.of(context);
    final textTheme = Theme.of(context).textTheme;
    final status = switch (controller.status) {
      LocalMcpStatus.off => '当前未运行',
      LocalMcpStatus.starting => '正在启动…',
      LocalMcpStatus.running =>
        controller.usingLegacyShortcut ? '运行中（由旧快捷方式临时启用）' : '运行中',
      LocalMcpStatus.credentialUnavailable => '未运行：本机令牌缺失、无效或权限不符',
      LocalMcpStatus.listenerUnavailable => '未运行：无法监听本机端口，可能已被占用',
      LocalMcpStatus.preferenceUnavailable =>
        controller.listening
            ? '运行中，但无法保存本机设置'
            : (controller.enabled
                  ? '本次未运行，但关闭状态未保存；下次启动可能仍会启用'
                  : '未运行：无法读取或保存本机设置'),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SectionHeader(title: '本机 MCP'),
        const SizedBox(height: 10),
        AppCard(
          showShadow: false,
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                title: const Text('启用本机 MCP'),
                subtitle: Text(status),
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                value: controller.enabled,
                onChanged: controller.busy ? null : controller.setEnabled,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '仅允许持有令牌的本机客户端连接。开启后随 FocusFlow 启动，退出应用后断开。',
                  style: textTheme.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ),
              if (controller.listening) ...[
                const SizedBox(height: 10),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: SelectableText(LocalMcpSettingsController.address),
                ),
              ],
              if (controller.listening ||
                  (controller.enabled &&
                      (controller.status ==
                              LocalMcpStatus.credentialUnavailable ||
                          controller.status ==
                              LocalMcpStatus.listenerUnavailable)))
                Wrap(
                  spacing: 8,
                  children: [
                    if (controller.usingLegacyShortcut && controller.listening)
                      TextButton(
                        onPressed: controller.busy
                            ? null
                            : () => controller.setEnabled(true),
                        child: const Text('保存为常用设置'),
                      ),
                    if (controller.enabled && !controller.listening)
                      TextButton(
                        onPressed: controller.busy ? null : controller.retry,
                        child: const Text('重试连接'),
                      ),
                    if (controller.listening)
                      TextButton(
                        onPressed: () async {
                          final path =
                              LocalMcpSettingsController.credentialPath;
                          if (path == null) return;
                          try {
                            await Clipboard.setData(ClipboardData(text: path));
                            if (context.mounted) {
                              showAppToast(context, '已复制令牌文件路径（不含令牌）');
                            }
                          } on PlatformException {
                            if (context.mounted) {
                              showAppToast(context, '无法复制文件路径');
                            }
                          }
                        },
                        child: const Text('复制令牌文件路径'),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}
