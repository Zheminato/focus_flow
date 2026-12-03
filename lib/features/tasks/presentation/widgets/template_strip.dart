import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/state/app_scope.dart';
import '../../../../app/state/app_state.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/task_timer_config.dart';
import '../../../../shared/models/timer_template.dart';
import '../timer_templates_page.dart';

/// 计时模板条：新建 / 编辑计时项时，点一下就能套用一套参数。
///
/// 模板只提供参数，不保存任何进度；套用之后再改数字也不会反向影响模板，
/// 这一点和「复制一条计时项」是不同的操作。
class TemplateStrip extends StatelessWidget {
  const TemplateStrip({
    super.key,
    required this.onApply,
    this.onSaveCurrent,
  });

  /// 选中模板：把参数填进表单
  final ValueChanged<TaskTimerConfig> onApply;

  /// 把当前表单里的参数存成新模板（可选）
  final VoidCallback? onSaveCurrent;

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final List<TimerTemplate> templates = state.timerTemplates;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              copy.templateSectionTitle,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: palette.textSecondary),
            ),
            const Spacer(),
            if (onSaveCurrent != null)
              TextButton(
                onPressed: onSaveCurrent,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(
                  copy.templateSaveFromTask,
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (BuildContext _) => const TimerTemplatesPage(),
                ),
              ),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(
                copy.templateManage,
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        SizedBox(
          height: 46,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: templates.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (BuildContext context, int index) {
              final TimerTemplate template = templates[index];
              return _TemplateChip(
                template: template,
                onTap: () => onApply(template.config),
              );
            },
          ),
        ),
        const SizedBox(height: 2),
        Text(
          copy.templatePickHint,
          style: TextStyle(fontSize: 10.5, color: palette.textTertiary),
        ),
      ],
    );
  }
}

class _TemplateChip extends StatelessWidget {
  const _TemplateChip({required this.template, required this.onTap});

  final TimerTemplate template;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: palette.cardSubtle,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  template.name,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: palette.textPrimary,
                  ),
                ),
                if (template.builtin) ...<Widget>[
                  const SizedBox(width: 4),
                  Icon(
                    Icons.verified_outlined,
                    size: 11,
                    color: scheme.primary.withValues(alpha: 0.8),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Text(
              template.summary,
              style: TextStyle(
                fontSize: 10,
                height: 1.2,
                color: palette.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
