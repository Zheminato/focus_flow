import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/task_item.dart';
import '../../../../shared/utils/feedback.dart';
import '../../application/timer_controller.dart';
import '../../domain/timer_mode.dart';

/// 计时相关的弹窗与选择器。
///
/// 集中在这里，卡片本身只负责布局与按钮，避免一个文件里堆十几个对话框。

/// 结束本次计时（正计时 / 倒计时）。
///
/// 与「重置」的区别写在正文里：结束会把这段时间记下来，重置是清零。
Future<void> showFinishTimerDialog(
  BuildContext context, {
  required TimerController controller,
}) async {
  final AppCopy copy = CopyScope.of(context);
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      return AlertDialog(
        title: Text(copy.timerFinishTitle),
        content: Text(copy.timerFinishMessage),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(copy.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(copy.timerFinishAction),
          ),
        ],
      );
    },
  );
  if (confirmed == true) {
    controller.finish();
  }
}

/// 重置。
///
/// 番茄钟需要区分「只清这一轮」和「整个循环重来」，因此用三项选择；
/// 其它模式只有一种重置，用普通确认框即可。
Future<void> showResetTimerDialog(
  BuildContext context, {
  required TimerController controller,
}) async {
  final AppCopy copy = CopyScope.of(context);

  if (controller.mode != TimerMode.pomodoro) {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(copy.timerGiveUpTitle),
          content: Text(copy.timerGiveUpMessage),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(copy.timerGiveUpCancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(copy.timerGiveUpConfirm),
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      controller.reset();
    }
    return;
  }

  final _PomodoroResetChoice? choice =
      await showModalBottomSheet<_PomodoroResetChoice>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      return _SheetShell(
        title: copy.timerResetTitle,
        children: <Widget>[
          _SheetAction(
            icon: Icons.replay_rounded,
            label: copy.timerResetCurrentPhase,
            onTap: () => Navigator.of(sheetContext).pop(
              _PomodoroResetChoice.currentPhase,
            ),
          ),
          _SheetAction(
            icon: Icons.restart_alt_rounded,
            label: copy.timerResetAll,
            onTap: () => Navigator.of(sheetContext).pop(
              _PomodoroResetChoice.wholeCycle,
            ),
          ),
        ],
      );
    },
  );

  switch (choice) {
    case _PomodoroResetChoice.currentPhase:
      controller.reset();
    case _PomodoroResetChoice.wholeCycle:
      controller.resetPomodoroCycle();
    case null:
      break;
  }
}

enum _PomodoroResetChoice { currentPhase, wholeCycle }

/// 自定义倒计时时长。
///
/// 只接受 1～1440 的整数分钟：0、负数、小数、字母都会被拦下并给出明确提示。
Future<void> showCustomDurationDialog(
  BuildContext context, {
  required TimerController controller,
}) async {
  final AppCopy copy = CopyScope.of(context);
  final TextEditingController textController = TextEditingController(
    text: '${controller.countdownMinutes}',
  );
  final ValueNotifier<String?> errorNotifier = ValueNotifier<String?>(null);

  final int? minutes = await showDialog<int>(
    context: context,
    builder: (BuildContext dialogContext) {
      void submit() {
        final String raw = textController.text.trim();
        final int? value = int.tryParse(raw);
        if (value == null ||
            value < TimerController.minCountdownMinutes ||
            value > TimerController.maxCountdownMinutes) {
          errorNotifier.value = copy.timerCustomDurationInvalid;
          return;
        }
        Navigator.of(dialogContext).pop(value);
      }

      return AlertDialog(
        title: Text(copy.timerCustomDurationTitle),
        content: ValueListenableBuilder<String?>(
          valueListenable: errorNotifier,
          builder: (BuildContext context, String? error, Widget? child) {
            return TextField(
              controller: textController,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => submit(),
              onChanged: (_) {
                if (errorNotifier.value != null) {
                  errorNotifier.value = null;
                }
              },
              decoration: InputDecoration(
                hintText: copy.timerCustomDurationHint,
                errorText: error,
                errorMaxLines: 2,
              ),
            );
          },
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(copy.cancel),
          ),
          TextButton(onPressed: submit, child: Text(copy.confirm)),
        ],
      );
    },
  );

  textController.dispose();
  errorNotifier.dispose();

  if (minutes != null) {
    final bool ok = controller.setCountdownMinutes(minutes);
    if (!ok && context.mounted) {
      showAppToast(context, copy.timerCustomDurationInvalid);
    }
  }
}

/// 选择本次专注关联的待办。
///
/// 只列出今天还没完成的任务：已完成的再去专注意义不大，
/// 也避免列表被历史任务撑长。
///
/// 返回 `true` 表示跳转到了「不关联」，`false` 表示选了某条任务，
/// `null` 表示用户直接关掉了弹窗（什么都不做）。
Future<void> showTaskPicker(
  BuildContext context, {
  required TimerController controller,
  required List<TaskItem> tasks,
}) async {
  final AppCopy copy = CopyScope.of(context);
  final AppPalette palette = AppPalette.of(context);

  final Object? selected = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      return _SheetShell(
        title: copy.timerTaskPicker,
        children: <Widget>[
          if (tasks.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 14),
              child: Text(
                copy.timerNoTask,
                style: TextStyle(fontSize: 13, color: palette.textSecondary),
              ),
            ),
          for (final TaskItem task in tasks)
            _SheetAction(
              icon: Icons.play_circle_outline_rounded,
              label: task.title,
              trailing: task.tag,
              onTap: () => Navigator.of(sheetContext).pop(task),
            ),
          _SheetAction(
            icon: Icons.remove_circle_outline_rounded,
            label: copy.timerClearTask,
            onTap: () => Navigator.of(sheetContext).pop(_clearTask),
          ),
        ],
      );
    },
  );

  if (selected == null) {
    return;
  }
  if (selected == _clearTask) {
    controller.attachTask(null, null);
    return;
  }
  final TaskItem task = selected as TaskItem;
  controller.attachTask(task.id, task.title);
}

/// 「不关联任务」的哨兵值：区分「没选」和「主动清空」
const Object _clearTask = Object();

/// 统一的底部弹窗外壳：圆角 + 标题 + 安全区。
class _SheetShell extends StatelessWidget {
  const _SheetShell({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;

    return SafeArea(
      top: false,
      child: Padding(
        // 顶部留白给系统自带的拖拽条让位（主题里 showDragHandle 已开启），
        // 这里不再自绘一条，否则会叠成两条横线。
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(title, style: textTheme.titleMedium),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 18, color: palette.textSecondary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.35,
                  color: palette.textPrimary,
                ),
              ),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: 8),
              Text(
                trailing!,
                style: TextStyle(fontSize: 11, color: palette.textTertiary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
