import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/copy_provider.dart';
import '../../../../app/state/app_scope.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../plans/presentation/widgets/planner_interactions.dart';
import '../../../statistics/presentation/focus_history_page.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/task_item.dart';
import '../../../../shared/models/task_timer_config.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/utils/timer_summary.dart';
import '../../../timer/application/timer_scope.dart';
import '../../../timer/domain/timer_mode.dart';
import '../../../timer/domain/timer_status.dart';
import '../../../timer/presentation/focus_timer_page.dart';
import '../../../timer/presentation/widgets/desktop_mini_frame.dart';

/// Countdown and task selection live together, but share the existing timer.
class DesktopTimerWorkspace extends StatelessWidget {
  const DesktopTimerWorkspace({
    super.key,
    required this.list,
    required this.compactTools,
    required this.task,
    this.freeConfig,
    required this.onStartTask,
  });

  final Widget list;
  final Widget compactTools;
  final TaskItem? task;
  final TaskTimerConfig? freeConfig;
  final VoidCallback onStartTask;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, limits) {
          final wide = limits.maxWidth >= 650;
          if (!wide) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  compactTools,
                  const SizedBox(height: 10),
                  _ClockStage(
                    task: task,
                    freeConfig: freeConfig,
                    onStartTask: onStartTask,
                    clockSize: (limits.maxWidth * .57).clamp(120.0, 250.0),
                  ),
                ],
              ),
            );
          }

          return Row(
            children: [
              SizedBox(
                width: (limits.maxWidth * .28).clamp(236.0, 282.0),
                height: double.infinity,
                child: SingleChildScrollView(
                  key: const PageStorageKey('desktop-timer-projects'),
                  padding: const EdgeInsets.fromLTRB(22, 25, 18, 20),
                  child: list,
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: palette.border),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final height = math.max(0.0, box.maxHeight - 32);
                    final diameter = math
                        .min(box.maxWidth * .66, height * .59)
                        .clamp(130.0, 360.0);
                    return SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 18,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: height),
                        child: Center(
                          child: _ClockStage(
                            task: task,
                            freeConfig: freeConfig,
                            onStartTask: onStartTask,
                            clockSize: diameter,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class DesktopTimerTaskRow extends StatelessWidget {
  const DesktopTimerTaskRow({
    super.key,
    required this.task,
    required this.selected,
    required this.running,
    required this.isSample,
    required this.onTap,
    required this.onEdit,
    required this.onLongPress,
  });

  final TaskItem task;
  final bool selected;
  final bool running;
  final bool isSample;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final copy = CopyScope.of(context);
    final primary = theme.colorScheme.primary;
    return Material(
      color: selected ? primary.withValues(alpha: .105) : Colors.transparent,
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: selected ? primary.withValues(alpha: .34) : Colors.transparent,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              selected: selected,
              button: true,
              child: InkWell(
                key: ValueKey('desktop-timer-pick-' + task.id),
                onTap: onTap,
                onLongPress: onLongPress,
                onSecondaryTap: onLongPress,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(11, 10, 2, 10),
                  child: Row(
                    children: [
                      Icon(
                        running
                            ? Icons.graphic_eq_rounded
                            : switch (task.timerConfig.mode) {
                                TimerMode.pomodoro => Icons.timelapse_rounded,
                                TimerMode.countdown =>
                                  Icons.hourglass_bottom_rounded,
                                TimerMode.stopwatch => Icons.timer_outlined,
                              },
                        size: 19,
                        color: selected || running
                            ? primary
                            : palette.textSecondary,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              task.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                taskTimerSummary(copy, task.timerConfig),
                                if (running) '当前计时',
                                if (isSample && !running) '示例',
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: palette.textSecondary,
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
          ),
          if (onEdit != null)
            IconButton(
              tooltip: '编辑计时项',
              icon: const Icon(Icons.more_horiz_rounded, size: 19),
              onPressed: onEdit,
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 11),
              child: Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked,
                size: 19,
              ),
            ),
        ],
      ),
    );
  }
}

class _ClockStage extends StatelessWidget {
  const _ClockStage({
    required this.task,
    required this.freeConfig,
    required this.onStartTask,
    required this.clockSize,
  });
  final TaskItem? task;
  final TaskTimerConfig? freeConfig;
  final VoidCallback onStartTask;
  final double clockSize;

  @override
  Widget build(BuildContext context) {
    final timer = TimerScope.of(context);
    final palette = AppPalette.of(context);
    final copy = CopyScope.of(context);
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final status = timer.status;
    final locked = timer.isLocked;
    final planLink = timer.state.planLink;
    final linkedPlan = planLink == null
        ? null
        : AppScope.of(context).planById(planLink.planId);
    final sameContext = freeConfig != null
        ? planLink == null &&
              timer.state.taskId == null &&
              timer.state.mode == freeConfig!.mode
        : planLink != null || task == null || task?.id == timer.state.taskId;
    // The mini window and restored snapshots can leave the next Pomodoro
    // work interval staged. Do not reconfigure it from the selected preset.
    final preparedRound =
        status == TimerStatus.idle &&
        timer.mode == TimerMode.pomodoro &&
        timer.state.completedWorkRounds > 0 &&
        !timer.state.phase.isBreak &&
        !timer.isPomodoroCycleDone &&
        sameContext;
    final presentingState =
        locked ||
        preparedRound ||
        (status == TimerStatus.finished && sameContext);
    final transition =
        presentingState &&
        status == TimerStatus.finished &&
        timer.mode == TimerMode.pomodoro &&
        !timer.isPomodoroCycleDone;
    final mode = presentingState
        ? timer.mode
        : freeConfig?.mode ?? task?.timerConfig.mode ?? timer.mode;
    final config = freeConfig ?? task?.timerConfig;
    final finished = presentingState && status == TimerStatus.finished;
    final seconds = presentingState || config == null
        ? (finished && mode != TimerMode.stopwatch ? 0 : timer.displaySeconds)
        : switch (config.mode) {
            TimerMode.stopwatch => 0,
            TimerMode.countdown => config.countdownSeconds,
            TimerMode.pomodoro => config.focusMinutes * 60,
          };
    final resting =
        presentingState &&
        mode == TimerMode.pomodoro &&
        timer.state.phase.isBreak;
    final statusText = switch (presentingState ? status : TimerStatus.idle) {
      TimerStatus.idle => copy.timerStatusIdle,
      TimerStatus.running =>
        resting ? copy.timerStatusBreak : copy.timerStatusRunning,
      TimerStatus.paused => copy.timerStatusPaused,
      TimerStatus.finished =>
        resting
            ? copy.timerBreakFinished
            : mode == TimerMode.pomodoro && timer.isPomodoroCycleDone
            ? '本组番茄已完成'
            : '本轮已结束',
    };
    final modeText = switch (mode) {
      TimerMode.stopwatch => '正计时',
      TimerMode.countdown => '倒计时',
      TimerMode.pomodoro =>
        presentingState && timer.state.phase.isBreak ? '番茄休息' : '番茄专注',
    };
    final actionLabel = switch (status) {
      TimerStatus.running => copy.timerPause,
      TimerStatus.paused => copy.timerResume,
      _ when (transition && resting) || preparedRound => copy.timerNextRound,
      _ when transition =>
        timer.nextBreakPhase.name == 'longBreak'
            ? copy.timerStartLongBreak
            : copy.timerStartBreak,
      TimerStatus.finished when finished && mode == TimerMode.pomodoro =>
        copy.timerRestart,
      _ => copy.timerStart,
    };

    final nextMinutes = timer.state.phase.isBreak
        ? timer.config.focusMinutes
        : (timer.nextBreakPhase.name == 'longBreak'
              ? timer.config.longBreakMinutes
              : timer.config.shortBreakMinutes);

    void action() {
      if (status == TimerStatus.running) {
        timer.pause();
      } else if (status == TimerStatus.paused) {
        timer.resume();
      } else if (transition) {
        if (timer.state.phase.isBreak) {
          timer.startNextRound(autoStart: true);
        } else {
          timer.startBreak();
        }
      } else if (preparedRound) {
        timer.start();
      } else if (finished &&
          mode == TimerMode.pomodoro &&
          timer.isPomodoroCycleDone) {
        timer.restartPomodoroCycle();
      } else if (freeConfig != null) {
        timer.startFree(freeConfig!);
      } else if (task != null) {
        onStartTask();
      } else {
        timer.start();
      }
    }

    void prepareDisplay() {
      final selected = task;
      if (!presentingState && freeConfig != null) {
        timer.startFree(freeConfig!, autoStart: false);
      } else if (!presentingState && selected != null) {
        // Only stage an idle preview; never replace a timer in progress.
        timer.startForTask(selected, selected.timerConfig, autoStart: false);
      }
    }

    Future<void> finish() async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(copy.timerFinishTitle),
          content: Text(copy.timerFinishMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(copy.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(copy.timerFinishAction),
            ),
          ],
        ),
      );
      if (confirmed == true && context.mounted && timer.status.isActive)
        timer.finish();
    }

    final timeAdjustable = locked && mode != TimerMode.stopwatch;
    final clockFace = Stack(
      fit: StackFit.expand,
      alignment: Alignment.center,
      children: [
        ExcludeSemantics(
          child: CircularProgressIndicator(
            value: presentingState && !finished && mode != TimerMode.stopwatch
                ? timer.progress.clamp(0.0, 1.0)
                : 0,
            strokeWidth: clockSize >= 220 ? 5 : 4,
            strokeCap: StrokeCap.round,
            trackGap: 0,
            color: primary,
            backgroundColor: primary.withValues(alpha: .14),
          ),
        ),
        Center(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: timeAdjustable
                  ? math.min(50, clockSize * .25)
                  : clockSize * .14,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                DateLabels.timerClock(seconds),
                key: const ValueKey('desktop-focus-clock-value'),
                style: theme.textTheme.displayLarge?.copyWith(
                  fontSize: clockSize * .252,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  letterSpacing: -1.8,
                  color: palette.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ],
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              (presentingState
                      ? (planLink?.titleSnapshot ?? timer.state.taskTitle)
                      : task?.title) ??
                  '自由专注',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              [
                finished || (resting && status == TimerStatus.running)
                    ? statusText
                    : '$modeText · $statusText',
                if (presentingState &&
                    mode == TimerMode.pomodoro &&
                    timer.state.completedWorkRounds > 0)
                  copy.timerPomodoroRound(timer.state.completedWorkRounds),
              ].join(' · '),
              style: theme.textTheme.labelMedium?.copyWith(
                color: palette.textSecondary,
              ),
            ),
            if (presentingState && planLink != null)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  switch (linkedPlan?.status) {
                    PlanStatus.pending => '关联计划 · 未完成',
                    PlanStatus.completed => '关联计划 · 已完成',
                    PlanStatus.abandoned => '关联计划 · 已放弃',
                    null => '计划已删除 · 保留专注关联',
                  },
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ),
            const SizedBox(height: 21),
            SizedBox.square(
              key: const ValueKey('desktop-focus-clock'),
              dimension: clockSize,
              child: timeAdjustable
                  ? _HoverClockControls(
                      inset: math.max(0, clockSize * .14 - 15),
                      canAdjust: timer.canAdjustActiveDuration,
                      adjust: timer.adjustActiveDuration,
                      startTime:
                          timer.state.sessionStartedAt ?? timer.state.startedAt,
                      endTime: () {
                        final active = timer.state;
                        final started = active.startedAt;
                        if (started != null &&
                            timer.status == TimerStatus.running) {
                          return started
                              .add(
                                Duration(
                                  seconds:
                                      active.targetSeconds -
                                      active.accumulatedSeconds,
                                ),
                              )
                              .toLocal();
                        }
                        return timer.clock.now().toLocal().add(
                          Duration(seconds: timer.displaySeconds),
                        );
                      },
                      child: clockFace,
                    )
                  : clockFace,
            ),
            const SizedBox(height: 21),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 130, minHeight: 44),
              child: FilledButton.icon(
                key: const ValueKey('desktop-focus-primary'),
                onPressed: action,
                icon: Icon(
                  status == TimerStatus.running
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
                label: Text(
                  transition ? '$actionLabel · $nextMinutes 分钟' : actionLabel,
                ),
              ),
            ),
            if (finished && planLink != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  TextButton(
                    key: const ValueKey('plan-focus-continue'),
                    onPressed: linkedPlan?.status != PlanStatus.pending
                        ? null
                        : transition
                        ? action
                        : timer.mode == TimerMode.pomodoro
                        ? () => timer.restartPomodoroCycle(retainPlan: true)
                        : () => timer.start(retainPlan: true),
                    child: const Text('继续同一计划'),
                  ),
                  TextButton(
                    key: const ValueKey('plan-focus-mark-complete'),
                    onPressed: linkedPlan?.status != PlanStatus.pending
                        ? null
                        : () {
                            final plan = AppScope.of(context)
                                .planById(planLink.planId);
                            if (plan?.status == PlanStatus.pending) {
                              PlannerInteractions(context)
                                  .setStatus(plan!, PlanStatus.completed);
                            }
                          },
                    child: const Text('完成计划'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) =>
                            FocusHistoryPage(planId: planLink.planId),
                      ),
                    ),
                    child: const Text('查看该计划记录'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                if (locked)
                  IconButton(
                    tooltip: copy.timerFinishAction,
                    onPressed: finish,
                    icon: const Icon(Icons.stop_rounded),
                  )
                else if (presentingState)
                  IconButton(
                    tooltip: copy.timerResetTooltip,
                    onPressed: timer.reset,
                    icon: const Icon(Icons.replay_rounded),
                  ),
                TextButton.icon(
                  onPressed: () {
                    prepareDisplay();
                    Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => FocusTimerPage(suggestedTask: task),
                      ),
                    );
                  },
                  icon: const Icon(Icons.fullscreen_rounded, size: 17),
                  label: const Text('专注显示'),
                ),
                TextButton.icon(
                  onPressed: () {
                    prepareDisplay();
                    DesktopMiniFrame.open(context);
                  },
                  icon: const Icon(
                    Icons.picture_in_picture_alt_rounded,
                    size: 17,
                  ),
                  label: const Text('迷你窗'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HoverClockControls extends StatefulWidget {
  const _HoverClockControls({
    required this.child,
    required this.inset,
    required this.canAdjust,
    required this.adjust,
    required this.startTime,
    required this.endTime,
  });
  final Widget child;
  final double inset;
  final bool Function(int) canAdjust;
  final bool Function(int) adjust;
  final DateTime? startTime;
  final DateTime Function() endTime;

  @override
  State<_HoverClockControls> createState() => _HoverClockControlsState();
}

class _HoverClockControlsState extends State<_HoverClockControls> {
  bool _hovered = false;
  bool _keyboardFocused = false;
  bool _touchRevealed = false;
  bool _fineAdjustment = false;

  @override
  void initState() {
    super.initState();
    _fineAdjustment = HardwareKeyboard.instance.isShiftPressed;
    HardwareKeyboard.instance.addHandler(_handleModifiers);
  }

  bool _handleModifiers(KeyEvent _) {
    final fine = HardwareKeyboard.instance.isShiftPressed;
    if (fine != _fineAdjustment) {
      setState(() => _fineAdjustment = fine);
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleModifiers);
    super.dispose();
  }

  String _timeRange() {
    final start = widget.startTime?.toLocal();
    final end = widget.endTime();
    final left = start == null ? '—' : DateLabels.time(start);
    final right = start != null && !DateUtils.isSameDay(start, end)
        ? DateLabels.monthDay(end) + ' ' + DateLabels.time(end)
        : DateLabels.time(end);
    return '$left – $right';
  }

  @override
  Widget build(BuildContext context) {
    final visible = _hovered || _keyboardFocused || _touchRevealed;
    final primary = Theme.of(context).colorScheme.primary;
    Widget button(bool minus) {
      final sign = minus ? -1 : 1;
      final enabled = widget.canAdjust(sign * (_fineAdjustment ? 1 : 5));
      return Align(
        alignment: minus ? Alignment.centerLeft : Alignment.centerRight,
        child: Padding(
          padding: minus
              ? EdgeInsets.only(left: widget.inset)
              : EdgeInsets.only(right: widget.inset),
          child: Semantics(
            label: minus ? '缩短本轮计时，按住 Shift 微调' : '延长本轮计时，按住 Shift 微调',
            child: IconButton(
              key: ValueKey(
                minus ? 'desktop-focus-adjust--5' : 'desktop-focus-adjust-5',
              ),
              color: primary,
              constraints: const BoxConstraints.tightFor(width: 34, height: 36),
              padding: EdgeInsets.zero,
              iconSize: 18,
              onPressed: enabled
                  ? () {
                      final step = HardwareKeyboard.instance.isShiftPressed
                          ? 1
                          : 5;
                      widget.adjust(sign * step);
                    }
                  : null,
              icon: Icon(minus ? Icons.remove_rounded : Icons.add_rounded),
            ),
          ),
        ),
      );
    }

    return MouseRegion(
      key: const ValueKey('desktop-focus-hover-region'),
      onEnter: (_) => setState(() {
        _hovered = true;
        _keyboardFocused = false;
        _touchRevealed = false;
      }),
      onExit: (_) => setState(() {
        _hovered = false;
      }),
      child: Focus(
        skipTraversal: true,
        canRequestFocus: false,
        onFocusChange: (focused) {
          final show = focused && !_hovered && !_touchRevealed;
          if (_keyboardFocused != show) {
            setState(() {
              _keyboardFocused = show;
            });
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTapUp: (details) {
                if (details.kind != PointerDeviceKind.mouse) {
                  setState(() {
                    _touchRevealed = !_touchRevealed;
                  });
                }
              },
              child: widget.child,
            ),
            if (visible)
              IgnorePointer(
                child: Align(
                  alignment: const Alignment(0, .46),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 19),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _timeRange(),
                        semanticsLabel: '开始与预计结束时间：' + _timeRange(),
                        key: const ValueKey('desktop-focus-adjusted-end'),
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: AppPalette.of(context).textSecondary,
                            ),
                      ),
                    ),
                  ),
                ),
              ),
            IgnorePointer(
              ignoring: !visible,
              child: AnimatedOpacity(
                key: const ValueKey('desktop-focus-hover-opacity'),
                opacity: visible ? 1 : 0,
                alwaysIncludeSemantics: true,
                duration: const Duration(milliseconds: 120),
                child: Stack(
                  fit: StackFit.expand,
                  children: [button(true), button(false)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
