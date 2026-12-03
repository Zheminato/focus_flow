import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_theme.dart';
import '../../../shared/models/timer_template.dart';
import '../../../shared/utils/feedback.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/round_back_button.dart';
import 'widgets/task_editor_sheet.dart';

/// 计时模板管理页：三个内置模板 + 用户自己配的模板。
///
/// 模板只是参数的集合，修改模板不会动到任何已经开始的计时；
/// 内置模板可以改参数，但不能删除（删了下次启动还会按固定 id 补回来，
/// 与其让人以为删掉了，不如直接说清楚）。
class TimerTemplatesPage extends StatelessWidget {
  const TimerTemplatesPage({super.key});

  Future<void> _edit(BuildContext context, {TimerTemplate? template}) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => TaskEditorSheet(
        initialTitleText: template?.name,
        initialConfig: template?.config,
        heading: template == null ? copy.templateAdd : copy.templatePageTitle,
        titleHint: copy.templateNameHint,
        submitLabel: copy.confirm,
        showTags: false,
        showTemplates: false,
        onSubmit: (TaskEditorResult result) {
          if (template == null) {
            state.addTimerTemplate(
              name: result.title,
              config: result.timerConfig,
            );
            if (context.mounted) {
              showAppToast(context, copy.templateCreatedToast);
            }
            return;
          }
          state.updateTimerTemplate(
            template.id,
            name: result.title,
            config: result.timerConfig,
          );
          if (context.mounted) {
            showAppToast(context, copy.templateUpdatedToast);
          }
        },
      ),
    );
  }

  Future<void> _delete(BuildContext context, TimerTemplate template) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    if (template.builtin) {
      showAppToast(context, copy.templateBuiltinLocked);
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(copy.templateDeleteTitle),
        content: Text(copy.templateDeleteMessage),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(copy.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(copy.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) {
      return;
    }
    if (state.deleteTimerTemplate(template.id) && context.mounted) {
      showAppToast(context, copy.templateDeletedToast);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final List<TimerTemplate> templates = state.timerTemplates;

    return Scaffold(
      body: AppPage(
        padding: const EdgeInsets.fromLTRB(
          AppDimens.pagePadding,
          8,
          AppDimens.pagePadding,
          AppDimens.pagePadding,
        ),
        children: <Widget>[
          const Align(
            alignment: Alignment.centerLeft,
            child: RoundBackButton(),
          ),
          const SizedBox(height: 16),
          PageHeader(
            title: copy.templatePageTitle,
            subtitle: copy.templatePageSubtitle,
            trailing: TextButton.icon(
              onPressed: () => _edit(context),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: Text(copy.templateAdd),
            ),
          ),
          const SizedBox(height: 20),
          if (templates.isEmpty)
            AppCard(
              showShadow: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  copy.tagEmpty,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: palette.textTertiary),
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final bool twoColumns = constraints.maxWidth >= 820;
                final double width = twoColumns
                    ? (constraints.maxWidth - 14) / 2
                    : constraints.maxWidth;
                return Wrap(
                  spacing: 14,
                  runSpacing: 12,
                  children: <Widget>[
                    for (final TimerTemplate template in templates)
                      SizedBox(
                        width: width,
                        child: _TemplateCard(
                          template: template,
                          onEdit: () => _edit(context, template: template),
                          onDelete: () => _delete(context, template),
                        ),
                      ),
                  ],
                );
              },
            ),
          const SizedBox(height: 60),
        ],
      ),
    );
  }
}

/// 模板卡片：左侧色块 + 名称 + 参数摘要，右侧编辑 / 删除
class _TemplateCard extends StatelessWidget {
  const _TemplateCard({
    required this.template,
    required this.onEdit,
    required this.onDelete,
  });

  final TimerTemplate template;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppCopy copy = CopyScope.of(context);

    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      onTap: onEdit,
      child: Row(
        children: <Widget>[
          Container(
            width: 3,
            height: 34,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        template.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                    if (template.builtin) ...<Widget>[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          copy.templateBuiltinBadge,
                          style: TextStyle(
                            fontSize: 9,
                            height: 1.2,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  template.summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.3,
                    color: palette.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: '',
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 17,
              color: palette.textTertiary,
            ),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
