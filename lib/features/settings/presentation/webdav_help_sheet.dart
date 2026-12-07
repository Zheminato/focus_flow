import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/copy/webdav_help_copy.dart';
import '../../../app/theme/app_palette.dart';

/// 打开 WebDAV 配置教程。
///
/// 做成弹窗而不是新页面：用户是「填到一半不知道地址怎么弄」才点进来的，
/// 关掉之后要立刻回到原来那排输入框，跳页再返回会把已经填的内容弄丢。
Future<void> showWebDavHelp(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext context) => const WebDavHelpSheet(),
  );
}

/// WebDAV 配置教程弹窗：顶部「帮助 / 关闭」，正文是步骤与注意事项。
class WebDavHelpSheet extends StatelessWidget {
  const WebDavHelpSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);
    final WebDavHelpCopy help = copy.webdavHelp;
    final Size screen = MediaQuery.sizeOf(context);

    return Dialog(
      backgroundColor: palette.card,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: screen.height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _header(context, help, palette),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      help.heading,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      help.intro,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.7,
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    for (int i = 0; i < help.steps.length; i++)
                      _Step(index: i + 1, text: help.steps[i]),
                    const SizedBox(height: 6),
                    Text(
                      help.notesTitle,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final String note in help.notes) _Note(text: note),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      decoration: BoxDecoration(
                        color: palette.cardSubtle,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        help.footer,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.6,
                          color: palette.textTertiary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context, WebDavHelpCopy help, AppPalette palette) {
    return Container(
      color: palette.cardSubtle,
      padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              help.dialogTitle,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: palette.textSecondary,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(help.closeLabel),
          ),
        ],
      ),
    );
  }
}

/// 编号步骤：数字放在淡色圆圈里，正文顶对齐。
class _Step extends StatelessWidget {
  const _Step({required this.index, required this.text});

  final int index;
  final String text;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.10),
              shape: BoxShape.circle,
            ),
            child: Text(
              '$index',
              style: TextStyle(
                fontSize: 11,
                height: 1,
                fontWeight: FontWeight.w700,
                color: scheme.primary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.65,
                  color: palette.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 注意事项：一个很小的圆点，不用项目符号字体。
class _Note extends StatelessWidget {
  const _Note({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                color: palette.textTertiary,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: palette.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
