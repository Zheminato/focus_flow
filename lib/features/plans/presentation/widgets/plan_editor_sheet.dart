import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/app_card.dart';

/// 计划编辑界面的提交结果。
@immutable
class PlanEditorResult {
  const PlanEditorResult({
    required this.title,
    required this.at,
    required this.note,
  });

  final String title;
  final DateTime at;
  final String note;
}

/// 新增 / 编辑计划的弹窗。
///
/// 只处理「什么时候做什么」：标题、日期、时间、备注，
/// 不涉及计时方式——那是待办自己的事。
class PlanEditorSheet extends StatefulWidget {
  const PlanEditorSheet({
    super.key,
    required this.initialDay,
    required this.onSubmit,
    this.initialPlan,
    this.initialTitle,
    this.onDelete,
  });

  /// 新建时的默认日期（编辑模式下由计划自身的 at 覆盖）
  final DateTime initialDay;

  /// 有值即编辑模式
  final PlanEntry? initialPlan;

  /// 新建时预填的「要做什么」（收集箱的笔记转过来时用），仍然可编辑
  final String? initialTitle;

  final void Function(PlanEditorResult result) onSubmit;

  /// 编辑模式下删除这条计划（由调用方弹确认框）
  final VoidCallback? onDelete;

  @override
  State<PlanEditorSheet> createState() => _PlanEditorSheetState();
}

class _PlanEditorSheetState extends State<PlanEditorSheet> {
  late final TextEditingController _titleController = TextEditingController(
    text: widget.initialPlan?.title ?? widget.initialTitle ?? '',
  );
  late final TextEditingController _noteController = TextEditingController(
    text: widget.initialPlan?.note ?? '',
  );

  late DateTime _at = widget.initialPlan?.at ?? _defaultTime(widget.initialDay);

  bool _titleInvalid = false;

  bool get _isEditing => widget.initialPlan != null;

  /// 新建的默认时间：选中的那天就取下一个整点，其它日期取上午 9 点
  static DateTime _defaultTime(DateTime day) {
    final DateTime now = DateTime.now();
    if (DateUtils.isSameDay(day, now)) {
      return DateTime(day.year, day.month, day.day, (now.hour + 1).clamp(0, 23));
    }
    return DateTime(day.year, day.month, day.day, 9);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: DateTime(_at.year - 2),
      lastDate: DateTime(_at.year + 3),
    );
    if (picked == null) {
      return;
    }
    setState(() {
      _at = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _at.hour,
        _at.minute,
      );
    });
  }

  Future<void> _pickTime() async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _at.hour, minute: _at.minute),
    );
    if (picked == null) {
      return;
    }
    setState(() {
      _at = DateTime(_at.year, _at.month, _at.day, picked.hour, picked.minute);
    });
  }

  void _submit() {
    final String title = _titleController.text.trim();
    _titleInvalid = title.isEmpty;
    if (_titleInvalid) {
      setState(() {});
      return;
    }
    widget.onSubmit(
      PlanEditorResult(
        title: title,
        at: _at,
        note: _noteController.text.trim(),
      ),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final AppCopy copy = CopyScope.of(context);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _isEditing ? copy.planEditTitle : copy.planSheetTitle,
                  style: textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _titleController,
                  autofocus:
                      !_isEditing && (widget.initialTitle ?? '').isEmpty,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  onChanged: (String value) {
                    if (_titleInvalid && value.trim().isNotEmpty) {
                      setState(() => _titleInvalid = false);
                    }
                  },
                  decoration: InputDecoration(
                    hintText: copy.planSheetHint,
                    errorText: _titleInvalid ? copy.planTitleRequired : null,
                  ),
                ),
                const SizedBox(height: 14),
                AppCard(
                  padding: EdgeInsets.zero,
                  showShadow: false,
                  child: Column(
                    children: <Widget>[
                      _PickerRow(
                        icon: Icons.event_rounded,
                        label: copy.planSheetDateLabel,
                        value: DateLabels.monthDayWithWeekday(_at),
                        onTap: _pickDate,
                      ),
                      Divider(height: 1, thickness: 1, color: palette.border),
                      _PickerRow(
                        icon: Icons.schedule_rounded,
                        label: copy.planSheetTimeLabel,
                        value: DateLabels.time(_at),
                        onTap: _pickTime,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _noteController,
                  maxLines: 2,
                  minLines: 1,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(hintText: copy.planSheetNoteHint),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _submit,
                    child: Text(
                      _isEditing ? copy.planEditSubmit : copy.planSheetSubmit,
                    ),
                  ),
                ),
                if (_isEditing && widget.onDelete != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onDelete!.call();
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: palette.quadrantColor(0),
                      ),
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 15,
                      ),
                      label: Text(copy.delete),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 一行「图标 + 标签 + 当前值 + 箭头」
class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 17, color: palette.textSecondary),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(fontSize: 13, color: palette.textSecondary),
            ),
            const Spacer(),
            Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: palette.textPrimary,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: palette.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}
