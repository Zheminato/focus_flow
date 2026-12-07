import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'desktop_mini_frame.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/state/app_scope.dart';
import '../../../../app/state/app_state.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/task_item.dart';
import '../../application/timer_controller.dart';
import '../../application/timer_scope.dart';
import '../../domain/pomodoro_phase.dart';
import '../../domain/timer_mode.dart';
import '../../domain/timer_status.dart';

import '../focus_timer_page.dart';

/// 计时页底部的常驻迷你条，类似音乐软件的底部播放条。
///
/// 计时状态是全局的，所以这一条在任何时候都能反映当前这次专注；
/// 点它进入全屏专注页，右侧按钮直接暂停 / 继续，不用多走一步。
class TimerMiniBar extends StatelessWidget {
  const TimerMiniBar({super.key});

  @override
  Widget build(BuildContext context) {
    // TimerScope.of 已建立依赖，控制器每次通知都会让这一条重绘
    final TimerController timer = TimerScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final TimerStatus status = timer.status;
    final String title = timer.state.taskTitle ?? copy.timerNoTask;
    final bool running = status == TimerStatus.running;
    final double progress = timer.progress;

    return Material(
      color: Colors.transparent,
      child: Container(
        height: 64,
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: palette.border),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: <Widget>[
            if (progress > 0)
              LinearProgressIndicator(
                value: progress,
                minHeight: 2,
                backgroundColor: Colors.transparent,
                color: Theme.of(context).colorScheme.primary,
              ),
            Expanded(
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: InkWell(
                      onTap: () => _openFullScreen(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              running
                                  ? Icons.graphic_eq_rounded
                                  : Icons.timer_outlined,
                              size: 20,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: palette.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _statusLabel(copy, timer),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: palette.textTertiary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: running ? copy.timerPause : copy.timerStart,
                    icon: Icon(
                      running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    ),
                    color: palette.textSecondary,
                    onPressed: () => _toggle(context, timer),
                  ),
                  IconButton(
                    tooltip: copy.focusTimerTitle,
                    icon: const Icon(Icons.fullscreen_rounded),
                    color: palette.textSecondary,
                    onPressed: () => _openFullScreen(context),
                  ),
                  if (Platform.isWindows)
                    IconButton(
                      tooltip: '桌面迷你计时器',
                      icon: const Icon(Icons.picture_in_picture_alt_rounded),
                      color: palette.textSecondary,
                      onPressed: () => DesktopMiniFrame.open(context),
                    ),
                  const SizedBox(width: 4),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _statusLabel(AppCopy copy, TimerController timer) {
    return switch (timer.status) {
      TimerStatus.idle => copy.timerStatusIdle,
      TimerStatus.running => copy.timerStatusRunning,
      TimerStatus.paused => copy.timerStatusPaused,
      TimerStatus.finished =>
        timer.mode == TimerMode.pomodoro && timer.state.phase.isBreak
            ? copy.timerBreakFinished
            : copy.timerStatusFinished,
    };
  }

  void _toggle(BuildContext context, TimerController timer) {
    switch (timer.status) {
      case TimerStatus.running:
        timer.pause();
      case TimerStatus.paused:
        timer.resume();
      case TimerStatus.idle:
        timer.start();
      case TimerStatus.finished:
        if (timer.mode == TimerMode.pomodoro) {
          if (timer.state.phase == PomodoroPhase.work) {
            timer.startBreak();
          } else {
            timer.startNextRound();
          }
          return;
        }
        timer.start();
    }
  }

  Future<void> _openFullScreen(BuildContext context) async {
    final AppState state = AppScope.of(context);
    final TaskItem? suggested = state.nextTask;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => FocusTimerPage(suggestedTask: suggested),
      ),
    );
  }
}
