import 'dart:io';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_typography.dart';
import '../../../shared/models/task_item.dart';
import '../../../shared/utils/date_labels.dart';
import '../../../shared/utils/feedback.dart';
import '../application/timer_controller.dart';
import '../application/timer_scope.dart';
import '../domain/pomodoro_phase.dart';
import '../domain/timer_mode.dart';
import '../domain/timer_state.dart';
import '../domain/timer_status.dart';
import 'widgets/timer_dialogs.dart';

/// 全屏专注页：从计时页底部的迷你条点进来。
///
/// 版面按「长时间盯着看」来排：
///
/// ```
/// 收起                         重置      ← 顶栏，只有两个图标
/// 「组名」· 第 2 / 5 项   退出   ▬▬▬▬▭▭   ← 计时集进度（只在跑计时集时出现）
///        正计时  倒计时  番茄钟            ← 模式切换，小字，运行中变暗
///        15 分钟 25 分钟 …               ← 时长选择（只在倒计时准备阶段）
///
///            ● 专注中 · 已完成 1 轮        ← 状态
///
///              24:59                    ← 时间：视觉中心
///          25 分钟专注                   ← 辅助说明
///
///           接下来 · 读完第三章       →   ← 当前任务
///        ┌      暂停      ┐             ← 主操作
///              结束本次                    ← 次级操作
/// ```
///
/// 时间的定位不用固定高度硬凑：整块内容用「最小高度 + spaceBetween」铺满
/// 屏幕。屏幕够高时上下两段自然贴边、时间落在垂直中间；屏幕矮、系统字体
/// 放大时内容整体变高，页面自己可以滚动，既不会溢出也不会有第二套布局。
class FocusTimerPage extends StatelessWidget {
  const FocusTimerPage({super.key, this.suggestedTask});

  /// 没主动关联任务时，默认提示的那条待办
  final TaskItem? suggestedTask;

  /// 倒计时的快捷时长
  static const List<int> _countdownOptions = <int>[15, 25, 45, 60];

  /// 左右留白 22：时间是全屏最宽的元素，留够边距才不会顶到屏幕边缘
  static const EdgeInsets _padding = EdgeInsets.fromLTRB(22, 6, 22, 18);

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);
    final TimerController timer = TimerScope.of(context);
    final TimerState state = timer.state;

    return Scaffold(
      // 边缘回弹时露出的底色与渐变尾部一致，不会闪出一条浅色
      backgroundColor: palette.heroGradient.last,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: palette.heroGradient,
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              return SingleChildScrollView(
                padding: _padding,
                // 平板横屏整页一千多 dp 宽，按钮和底部说明被拉成一条长线，
                // 视觉中心散掉；给内容一个上限并居中。
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: math.max(
                        0,
                        constraints.maxHeight - _padding.vertical,
                      ),
                      maxWidth: 760,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _buildTop(context, copy, timer, state, palette),
                        _buildCenter(copy, timer, state, palette),
                        _buildBottom(context, copy, timer, state, palette),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 顶部：收起 / 计时集进度 / 模式 / 时长
  // ---------------------------------------------------------------------------

  Widget _buildTop(
    BuildContext context,
    AppCopy copy,
    TimerController timer,
    TimerState state,
    AppPalette palette,
  ) {
    // 停下时才谈得上重置；番茄钟做完一轮也保留入口（轮数需要清零）
    final bool showReset =
        state.status != TimerStatus.idle || state.completedWorkRounds > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: 44,
          child: Row(
            children: <Widget>[
              _IconAction(
                icon: Icons.keyboard_arrow_down_rounded,
                tooltip: copy.aboutBack,
                color: palette.heroForeground,
                iconSize: 27,
                onTap: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(width: 6),
              Text(
                copy.focusTimerTitle,
                style: TextStyle(
                  fontSize: 15.5,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: palette.heroForeground,
                ),
              ),
              const Spacer(),
              if (showReset)
                _IconAction(
                  icon: Icons.restart_alt_rounded,
                  tooltip: copy.timerResetTooltip,
                  color: palette.heroMuted,
                  iconSize: 21,
                  onTap: () => showResetTimerDialog(context, controller: timer),
                ),
            ],
          ),
        ),
        if (timer.hasGroupRun) ...<Widget>[
          const SizedBox(height: 2),
          _GroupStrip(copy: copy, palette: palette, timer: timer),
        ],
        const SizedBox(height: 14),
        Center(
          child: _ModeSwitch(
            current: state.mode,
            locked: timer.isLocked,
            palette: palette,
            copy: copy,
            onSelect: (TimerMode mode) =>
                _selectMode(context, copy, timer, mode),
          ),
        ),
        if (state.mode == TimerMode.countdown && !timer.isLocked) ...<Widget>[
          const SizedBox(height: 12),
          _buildDurationRow(context, copy, timer, palette),
        ],
      ],
    );
  }

  Widget _buildDurationRow(
    BuildContext context,
    AppCopy copy,
    TimerController timer,
    AppPalette palette,
  ) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final int minutes in _countdownOptions)
          _DurationPill(
            label: copy.timerDurationChip(minutes),
            selected: timer.countdownMinutes == minutes,
            palette: palette,
            onTap: () => timer.setCountdownMinutes(minutes),
          ),
        _DurationPill(
          label: copy.timerCustomDuration,
          selected: !_countdownOptions.contains(timer.countdownMinutes),
          palette: palette,
          onTap: () => showCustomDurationDialog(context, controller: timer),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 中间：状态 / 时间 / 说明
  // ---------------------------------------------------------------------------

  Widget _buildCenter(
    AppCopy copy,
    TimerController timer,
    TimerState state,
    AppPalette palette,
  ) {
    final String? hint = _hintText(copy, timer, state);
    final int resultSeconds = state.resultSeconds ?? 0;
    final String? result =
        state.status == TimerStatus.finished && resultSeconds > 0
        ? _resultText(copy, state)
        : null;
    final bool pomodoro = state.mode == TimerMode.pomodoro;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Center(
          child: _StatusLine(
            label: _statusLabel(copy, state),
            active: state.status == TimerStatus.running,
            note: pomodoro && state.completedWorkRounds > 0
                ? copy.timerPomodoroRound(state.completedWorkRounds)
                : null,
            palette: palette,
          ),
        ),
        const SizedBox(height: 24),
        _Clock(seconds: timer.displaySeconds, palette: palette),
        if (hint != null) ...<Widget>[
          const SizedBox(height: 14),
          Center(
            child: _SecondaryLine(
              text: hint,
              icon: Icons.schedule_rounded,
              palette: palette,
            ),
          ),
        ],
        if (result != null) ...<Widget>[
          const SizedBox(height: 10),
          Center(
            child: _SecondaryLine(
              text: result,
              icon: Icons.check_circle_outline_rounded,
              palette: palette,
            ),
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 底部：当前任务 / 主操作 / 次级操作
  // ---------------------------------------------------------------------------

  Widget _buildBottom(
    BuildContext context,
    AppCopy copy,
    TimerController timer,
    TimerState state,
    AppPalette palette,
  ) {
    // 番茄钟中途不做「结束本次」：它属于「放弃本轮」，入口是顶部的重置，
    // 弹窗里会区分「只重置这一轮」和「整个循环重来」。
    final bool showFinish =
        state.status.isActive && state.mode != TimerMode.pomodoro;
    final (String label, IconData icon, VoidCallback action) = _primaryAction(
      copy,
      timer,
      state,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _TaskLine(
          label: copy.timerTaskHint(
            running: state.status.isActive,
            title: state.taskTitle ?? suggestedTask?.title,
          ),
          palette: palette,
          onTap: () => _pickTask(context, copy, timer),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 62,
          child: FilledButton.icon(
            onPressed: action,
            style: FilledButton.styleFrom(
              backgroundColor: palette.heroForeground,
              foregroundColor: palette.heroGradient.last,
              shape: const StadiumBorder(),
              textStyle: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
            icon: Icon(icon, size: 24),
            label: Text(label),
          ),
        ),
        // 「结束本次」出现 / 消失时高度不变，时间就不会跟着上下跳
        SizedBox(
          height: 40,
          child: showFinish
              ? Center(
                  child: TextButton(
                    onPressed: () =>
                        showFinishTimerDialog(context, controller: timer),
                    style: TextButton.styleFrom(
                      foregroundColor: palette.heroMuted,
                      minimumSize: const Size(0, 38),
                      textStyle: const TextStyle(fontSize: 13.5),
                    ),
                    child: Text(copy.timerFinishAction),
                  ),
                )
              : null,
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 文案
  // ---------------------------------------------------------------------------

  String _statusLabel(AppCopy copy, TimerState state) {
    final bool breakPhase =
        state.mode == TimerMode.pomodoro && state.phase.isBreak;
    return switch (state.status) {
      TimerStatus.idle => copy.timerStatusIdle,
      TimerStatus.running =>
        breakPhase ? copy.timerStatusBreak : copy.timerStatusRunning,
      TimerStatus.paused => copy.timerStatusPaused,
      TimerStatus.finished =>
        breakPhase ? copy.timerBreakFinished : copy.timerStatusFinished,
    };
  }

  /// 返回 null 表示这行不显示：正计时不需要解释「记录实际投入的时间」，
  /// 结束之后也不必再解释一遍目标时长，画面上只留真正有用的信息。
  String? _hintText(
    AppCopy copy,
    TimerController controller,
    TimerState state,
  ) {
    if (state.status == TimerStatus.paused) {
      return copy.timerPausedHint;
    }
    switch (state.mode) {
      case TimerMode.stopwatch:
        return null;
      case TimerMode.countdown:
        if (state.status == TimerStatus.finished) {
          return null;
        }
        return copy.timerDurationLabel(controller.countdownMinutes);
      case TimerMode.pomodoro:
        if (state.phase == PomodoroPhase.work &&
            state.status == TimerStatus.finished) {
          return null;
        }
        return '${copy.pomodoroPhaseLabel(state.phase)} · '
            '${copy.timerDurationChip(state.targetSeconds ~/ 60)}';
    }
  }

  /// 结束后的结果说明：时长 + 对应的任务（任务可能已被删除，此处只读快照）
  String _resultText(AppCopy copy, TimerState state) {
    final int minutes = ((state.resultSeconds ?? 0) / 60).round();
    final String summary = copy.timerSessionSummary(
      DateLabels.duration(minutes < 1 ? 1 : minutes),
    );
    final String? title = state.taskTitle;
    return title == null
        ? summary
        : '$summary · ${copy.timerSessionTask(title)}';
  }

  // ---------------------------------------------------------------------------
  // 交互
  // ---------------------------------------------------------------------------

  void _selectMode(
    BuildContext context,
    AppCopy copy,
    TimerController controller,
    TimerMode mode,
  ) {
    if (mode == controller.mode) {
      return;
    }
    if (!controller.selectMode(mode)) {
      showAppToast(context, copy.timerModeLockedToast);
    }
  }

  Future<void> _pickTask(
    BuildContext context,
    AppCopy copy,
    TimerController controller,
  ) async {
    if (controller.isLocked) {
      showAppToast(context, copy.timerTaskLockedToast);
      return;
    }
    final List<TaskItem> tasks = AppScope.of(context).tasks
        .where((TaskItem task) => !task.isDone)
        .toList(growable: false);
    await showTaskPicker(context, controller: controller, tasks: tasks);
  }

  (String, IconData, VoidCallback) _primaryAction(
    AppCopy copy,
    TimerController controller,
    TimerState state,
  ) {
    switch (state.status) {
      case TimerStatus.idle:
        return (copy.timerStart, Icons.play_arrow_rounded, controller.start);
      case TimerStatus.running:
        return (copy.timerPause, Icons.pause_rounded, controller.pause);
      case TimerStatus.paused:
        return (copy.timerResume, Icons.play_arrow_rounded, controller.resume);
      case TimerStatus.finished:
        if (state.mode == TimerMode.pomodoro) {
          if (state.phase == PomodoroPhase.work) {
            // 本任务设定的轮数已经做满：不再安排休息，回到起点重新来
            if (controller.isPomodoroCycleDone) {
              return (
                copy.timerRestart,
                Icons.replay_rounded,
                Platform.isWindows
                    ? controller.restartPomodoroCycle
                    : controller.resetPomodoroCycle,
              );
            }
            final bool longBreak =
                controller.nextBreakPhase == PomodoroPhase.longBreak;
            return (
              longBreak ? copy.timerStartLongBreak : copy.timerStartBreak,
              Icons.free_breakfast_rounded,
              controller.startBreak,
            );
          }
          return (
            copy.timerNextRound,
            Icons.skip_next_rounded,
            Platform.isWindows
                ? () => controller.startNextRound(autoStart: true)
                : controller.startNextRound,
          );
        }
        return (copy.timerRestart, Icons.replay_rounded, controller.start);
    }
  }
}

// -----------------------------------------------------------------------------
// 区块
// -----------------------------------------------------------------------------

/// 顶栏图标按钮：44×44 的点击区域，视觉上只有一枚图标
class _IconAction extends StatelessWidget {
  const _IconAction({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.iconSize,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final double iconSize;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      icon: Icon(icon, size: iconSize),
      style: IconButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size(44, 44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

/// 计时集进度：一行说明 + 一条细线，不抢时间的注意力
class _GroupStrip extends StatelessWidget {
  const _GroupStrip({
    required this.copy,
    required this.palette,
    required this.timer,
  });

  final AppCopy copy;
  final AppPalette palette;
  final TimerController timer;

  @override
  Widget build(BuildContext context) {
    final int total = timer.groupRunTotal;
    final int position = timer.groupRunPosition;
    final double ratio = total <= 0 ? 0 : (position / total).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(
              Icons.playlist_play_rounded,
              size: 15,
              color: palette.heroMuted,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                copy.groupRunning(timer.groupRunTitle ?? '', position, total),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.2,
                  color: palette.heroMuted,
                ),
              ),
            ),
            TextButton(
              onPressed: timer.stopGroup,
              style: TextButton.styleFrom(
                foregroundColor: palette.heroMuted,
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 12.5),
              ),
              child: Text(copy.groupExit),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Container(
          height: 3,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(999),
          ),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: ratio,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.heroForeground.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 模式切换：三个小字标签，选中项下方一个圆点。
///
/// 不用胶囊底块是刻意的——运行中它不该比时间更显眼；点了也只会提示
/// 「计时进行中，无法切换模式」。
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({
    required this.current,
    required this.locked,
    required this.palette,
    required this.copy,
    required this.onSelect,
  });

  final TimerMode current;
  final bool locked;
  final AppPalette palette;
  final AppCopy copy;
  final ValueChanged<TimerMode> onSelect;

  @override
  Widget build(BuildContext context) {
    String labelOf(TimerMode mode) => switch (mode) {
      TimerMode.stopwatch => copy.timerModeStopwatch,
      TimerMode.countdown => copy.timerModeCountdown,
      TimerMode.pomodoro => copy.timerModePomodoro,
    };

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final TimerMode mode in TimerMode.values)
          _ModeLabel(
            label: labelOf(mode),
            selected: mode == current,
            dimmed: locked && mode != current,
            palette: palette,
            onTap: () => onSelect(mode),
          ),
      ],
    );
  }
}

class _ModeLabel extends StatelessWidget {
  const _ModeLabel({
    required this.label,
    required this.selected,
    required this.dimmed,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool dimmed;
  final AppPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: dimmed ? 0.42 : 1,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.2,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? palette.heroForeground : palette.heroMuted,
                ),
              ),
              const SizedBox(height: 6),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? palette.heroForeground : Colors.transparent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 状态行：一个小圆点 + 状态名（+ 番茄钟轮数）
class _StatusLine extends StatelessWidget {
  const _StatusLine({
    required this.label,
    required this.active,
    required this.note,
    required this.palette,
  });

  final String label;
  final bool active;
  final String? note;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? palette.heroForeground : palette.heroMuted,
          ),
        ),
        const SizedBox(width: 9),
        Text(
          label,
          style: TextStyle(
            fontSize: 14.5,
            height: 1.2,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
            color: palette.heroForeground,
          ),
        ),
        if (note != null) ...<Widget>[
          const SizedBox(width: 10),
          Container(
            width: 1,
            height: 11,
            color: Colors.white.withValues(alpha: 0.26),
          ),
          const SizedBox(width: 10),
          Text(
            note!,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.2,
              color: palette.heroMuted,
            ),
          ),
        ],
      ],
    );
  }
}

/// 时间：整屏唯一的大号元素。
///
/// 外层给一个固定高度并只允许缩小（`scaleDown`），常规屏幕保持 112 号，
/// 窄屏 / 放大的系统字体才等比缩一点，永远不会撑破布局或被拉去填满宽度。
class _Clock extends StatelessWidget {
  const _Clock({required this.seconds, required this.palette});

  final int seconds;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 150,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.center,
        child: Text(
          DateLabels.timerClock(seconds),
          maxLines: 1,
          textAlign: TextAlign.center,
          style: AppTypography.numeric(
            size: 112,
            color: palette.heroForeground,
            weight: FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

/// 时间下方的次要说明（目标时长 / 暂停提示 / 结果）
class _SecondaryLine extends StatelessWidget {
  const _SecondaryLine({
    required this.text,
    required this.icon,
    required this.palette,
  });

  final String text;
  final IconData icon;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 14, color: palette.heroMuted),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            text,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.35,
              color: palette.heroMuted,
            ),
          ),
        ),
      ],
    );
  }
}

/// 当前任务：全屏页里它不该是小字备注，而是「我现在在做什么」
class _TaskLine extends StatelessWidget {
  const _TaskLine({
    required this.label,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final AppPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: palette.heroForeground,
                ),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 22,
              color: palette.heroMuted,
            ),
          ],
        ),
      ),
    );
  }
}

/// 倒计时时长胶囊
class _DurationPill extends StatelessWidget {
  const _DurationPill({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AppPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? palette.heroForeground
          : Colors.white.withValues(alpha: 0.1),
      shape: StadiumBorder(
        side: BorderSide(
          color: selected
              ? Colors.transparent
              : Colors.white.withValues(alpha: 0.2),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: selected
                  ? palette.heroGradient.last
                  : palette.heroForeground,
            ),
          ),
        ),
      ),
    );
  }
}
