import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../shared/utils/date_labels.dart';
import '../../application/timer_controller.dart';
import '../../application/timer_scope.dart';
import '../../domain/timer_mode.dart';
import '../../domain/timer_status.dart';

/// The Windows palette mirrors the same controller; the Navigator always stays mounted.
class DesktopMiniFrame extends StatefulWidget {
  const DesktopMiniFrame({super.key, required this.child});
  final Widget child;

  static Future<void> open(BuildContext context) async {
    await setVisible(context, true);
  }

  static Future<bool> setVisible(BuildContext context, bool visible) async {
    final state = context.findAncestorStateOfType<_DesktopMiniFrameState>();
    if (state == null) return false;
    if (visible) {
      await state._show();
      return state._visible;
    }
    return state._hide();
  }

  @override
  State<DesktopMiniFrame> createState() => _DesktopMiniFrameState();
}

class _DesktopMiniFrameState extends State<DesktopMiniFrame> {
  static const _channel = MethodChannel('focus_flow/desktop_mini');
  TimerController? _timer;
  bool _visible = false;
  bool _smokeScheduled = false;
  String? _lastSnapshot;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) _channel.setMethodCallHandler(_onNative);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!Platform.isWindows) return;
    final timer = TimerScope.maybeOf(context);
    if (!identical(timer, _timer)) {
      _timer?.removeListener(_push);
      _timer = timer;
      _timer?.addListener(_push);
    }
    if (_visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _push();
      });
    }
    if (!_smokeScheduled &&
        Platform.environment['FOCUSFLOW_TEST_MODE'] == '1' &&
        Platform.environment['FOCUSFLOW_TEST_OPEN_MINI'] == '1') {
      _smokeScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_show());
      });
    }
  }

  Map<String, Object> _snapshot(TimerController timer) {
    final mode = switch (timer.mode) {
      TimerMode.stopwatch => '正计时',
      TimerMode.countdown => '倒计时',
      TimerMode.pomodoro => timer.state.phase.isBreak ? '番茄休息' : '番茄专注',
    };
    final status = switch (timer.status) {
      TimerStatus.idle => '未开始',
      TimerStatus.running => '进行中',
      TimerStatus.paused => '已暂停',
      TimerStatus.finished => '已结束',
    };
    final seconds =
        timer.status == TimerStatus.finished &&
            timer.mode != TimerMode.stopwatch
        ? 0
        : timer.displaySeconds;
    return {
      'progress': timer.mode == TimerMode.stopwatch
          ? -1.0
          : timer.progress.clamp(0.0, 1.0).toDouble(),
      'running': timer.status == TimerStatus.running,
      'clock': DateLabels.timerClock(seconds),
      'dark': Theme.of(context).brightness == Brightness.dark,
      'details': '${timer.state.taskTitle ?? mode} · $status',
      'toggle': timer.status == TimerStatus.running
          ? '暂停'
          : (timer.status == TimerStatus.paused ? '继续' : '开始'),
    };
  }

  Future<void> _show() async {
    final timer = _timer;
    if (timer == null) return;
    try {
      final payload = _snapshot(timer);
      await _channel.invokeMethod<void>('show', payload);
      if (!mounted) return;
      _visible = true;
      _lastSnapshot = jsonEncode(payload);
      _push();
    } on PlatformException {
      _visible = false;
    } on MissingPluginException {
      _visible = false;
    }
  }

  Future<bool> _hide() async {
    try {
      await _channel.invokeMethod<void>('hide');
      _visible = false;
      _lastSnapshot = null;
      return true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  void _push() {
    final timer = _timer;
    if (!_visible || timer == null) return;
    final payload = _snapshot(timer);
    final serialized = jsonEncode(payload);
    if (serialized == _lastSnapshot) return;
    _lastSnapshot = serialized;
    unawaited(
      _channel.invokeMethod<void>('update', payload).catchError((Object _) {
        _visible = false;
      }),
    );
  }

  Future<void> _onNative(MethodCall call) async {
    if (call.method == 'closed') {
      _visible = false;
      return;
    }
    final timer = _timer;
    if (call.method != 'toggle' || timer == null) return;
    switch (timer.status) {
      case TimerStatus.running:
        timer.pause();
      case TimerStatus.paused:
        timer.resume();
      case TimerStatus.idle:
        timer.start();
      case TimerStatus.finished:
        if (timer.mode != TimerMode.pomodoro) {
          timer.start();
        } else if (timer.isPomodoroCycleDone) {
          timer.restartPomodoroCycle();
        } else if (timer.state.phase.isBreak) {
          timer.startNextRound(autoStart: true);
        } else {
          timer.startBreak();
        }
    }
  }

  @override
  void dispose() {
    _timer?.removeListener(_push);
    if (Platform.isWindows) {
      _channel.setMethodCallHandler(null);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
