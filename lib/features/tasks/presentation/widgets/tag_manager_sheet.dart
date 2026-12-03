import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/state/app_scope.dart';
import '../../../../app/state/app_state.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/tag.dart';
import '../../../../shared/utils/feedback.dart';

/// 新建一个标签并返回它的 id（供编辑器就地创建使用）。
///
/// [scope] 决定新建到哪一套：计划编辑器建的是计划标签，计时项编辑器建的是
/// 计时标签。两套互不相通，同一个名字可以各有一份。
Future<String?> showCreateTagDialog(
  BuildContext context, {
  TagScope scope = TagScope.plan,
}) async {
  final AppState state = AppScope.of(context);
  final AppCopy copy = CopyScope.of(context);
  final _TagDraft? draft = await showDialog<_TagDraft>(
    context: context,
    builder: (BuildContext dialogContext) => const _TagEditorDialog(),
  );
  if (draft == null) {
    return null;
  }
  final String? id = state.addTag(draft.name, color: draft.color, scope: scope)?.id;
  if (id != null && context.mounted) {
    showAppToast(context, copy.tagCreatedToast);
  }
  return id;
}

/// 打开标签管理面板
Future<void> showTagManagerSheet(
  BuildContext context, {
  TagScope scope = TagScope.plan,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) => TagManagerSheet(scope: scope),
  );
}

/// 标签管理：新建、改名、换色、删除。
///
/// 删除标签只摘掉实体上的关联，计划与计时项都不动——这一点在确认框里写清楚了，
/// 因为「删标签会不会把任务一起删掉」是用户最担心的事。
///
/// [scope] 指定管理哪一套标签：计划页管计划标签，计时页管计时标签。
class TagManagerSheet extends StatelessWidget {
  const TagManagerSheet({super.key, this.scope = TagScope.plan});

  final TagScope scope;

  Future<void> _edit(BuildContext context, {Tag? tag}) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final _TagDraft? draft = await showDialog<_TagDraft>(
      context: context,
      builder: (BuildContext dialogContext) => _TagEditorDialog(initial: tag),
    );
    if (draft == null) {
      return;
    }
    if (tag == null) {
      if (state.addTag(draft.name, color: draft.color, scope: scope) != null &&
          context.mounted) {
        showAppToast(context, copy.tagCreatedToast);
      }
      return;
    }
    state.updateTag(tag.id, name: draft.name, color: draft.color);
  }

  Future<void> _delete(BuildContext context, Tag tag) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(copy.tagDeleteTitle),
        content: Text(copy.tagDeleteMessage),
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
    if (state.deleteTag(tag.id) && context.mounted) {
      showAppToast(context, copy.tagDeletedToast);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final List<Tag> tags = state.tagsOf(scope);

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      copy.tagManageTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _edit(context),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: Text(copy.tagAdd),
                  ),
                ],
              ),
            ),
            Divider(height: 1, thickness: 1, color: palette.border),
            if (tags.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 28,
                ),
                child: Text(
                  copy.tagEmpty,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: palette.textTertiary),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: tags.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, thickness: 1, color: palette.border),
                  itemBuilder: (BuildContext context, int index) {
                    final Tag tag = tags[index];
                    return ListTile(
                      dense: true,
                      leading: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: tag.displayColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      title: Text(tag.name),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '',
                            icon: Icon(
                              Icons.edit_outlined,
                              size: 16,
                              color: palette.textTertiary,
                            ),
                            onPressed: () => _edit(context, tag: tag),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '',
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 16,
                              color: palette.textTertiary,
                            ),
                            onPressed: () => _delete(context, tag),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// 标签编辑结果
@immutable
class _TagDraft {
  const _TagDraft(this.name, this.color);

  final String name;
  final int color;
}

/// 新建 / 编辑一个标签：名称 + 六个候选色
class _TagEditorDialog extends StatefulWidget {
  const _TagEditorDialog({this.initial});

  final Tag? initial;

  @override
  State<_TagEditorDialog> createState() => _TagEditorDialogState();
}

class _TagEditorDialogState extends State<_TagEditorDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initial?.name ?? '',
  );
  late int _color = widget.initial?.color ?? Tag.defaultColors.first;
  bool _invalid = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.of(context).pop(_TagDraft(name, _color));
  }

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);

    return AlertDialog(
      title: Text(widget.initial == null ? copy.tagAdd : copy.tagManageTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          TextField(
            controller: _name,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (String value) {
              if (_invalid && value.trim().isNotEmpty) {
                setState(() => _invalid = false);
              }
            },
            decoration: InputDecoration(
              hintText: copy.tagNameHint,
              errorText: _invalid ? copy.errorEmptyInput : null,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            copy.tagColorLabel,
            style: TextStyle(fontSize: 12, color: palette.textSecondary),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            children: <Widget>[
              for (final int color in Tag.defaultColors)
                InkWell(
                  onTap: () => setState(() => _color = color),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: Color(color),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _color == color
                            ? Theme.of(context).colorScheme.onSurface
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(copy.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(copy.confirm)),
      ],
    );
  }
}
