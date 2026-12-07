import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../shared/models/task_item.dart';
import '../../../../shared/utils/timer_summary.dart';

/// 从候选计时项里多选几项，返回选中的条目；取消时返回 null。
///
/// 计时集列表页（往某一组追加）和编辑器（新建/编辑时加项）共用这一处，
/// 两边点「+」的行为因此完全一致：只挑计时项，不会弹出起名字的输入框。
Future<List<TaskItem>?> showGroupTaskPicker(
  BuildContext context, {
  required List<TaskItem> candidates,
  required AppCopy copy,
}) async {
  if (candidates.isEmpty) {
    return null;
  }
  final Set<String> selected = <String>{};

  final bool? confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      return StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    copy.groupPickerTitle,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.55,
                    ),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: candidates.length,
                      itemBuilder: (BuildContext context, int index) {
                        final TaskItem task = candidates[index];
                        final bool checked = selected.contains(task.id);
                        return CheckboxListTile(
                          value: checked,
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(task.title, maxLines: 1),
                          subtitle: Text(
                            taskTimerSummary(copy, task.timerConfig),
                            style: const TextStyle(fontSize: 11),
                          ),
                          onChanged: (bool? value) {
                            setSheetState(() {
                              if (value == true) {
                                selected.add(task.id);
                              } else {
                                selected.remove(task.id);
                              }
                            });
                          },
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: Text(copy.cancel),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () => Navigator.of(context).pop(true),
                        child: Text(copy.confirm),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
  if (confirmed != true) {
    return null;
  }
  return candidates
      .where((TaskItem task) => selected.contains(task.id))
      .toList(growable: false);
}
