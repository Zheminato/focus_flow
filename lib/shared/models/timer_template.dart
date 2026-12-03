import 'package:material_ui/material_ui.dart';

import '../../features/timer/domain/timer_mode.dart';
import 'task_timer_config.dart';

/// 一个计时模板。
///
/// 模板只保存「计时参数」，不保存任何计时进度或历史：
/// 用模板开始一次计时只是把参数复制过去，之后的运行与模板再无关系。
@immutable
class TimerTemplate {
  const TimerTemplate({
    required this.id,
    required this.name,
    required this.config,
    this.builtin = false,
    this.sortOrder = 0,
    required this.createdAt,
  });

  /// 内置模板 id。用固定 id 而不是随机 id：
  /// 每次启动都按 id 补写一次，用户删不掉、也改不坏（改参数会被保留）。
  static const String builtinStudy = 'builtin_study';
  static const String builtinDeepWork = 'builtin_deep_work';
  static const String builtinReading = 'builtin_reading';

  /// 三个内置模板的初始定义（普通学习 / 深度工作 / 短时阅读）
  static List<TimerTemplate> builtins() {
    final DateTime epoch = DateTime(2026, 1, 1);
    return <TimerTemplate>[
      TimerTemplate(
        id: builtinStudy,
        name: '普通学习',
        builtin: true,
        sortOrder: 0,
        createdAt: epoch,
        config: const TaskTimerConfig(
          mode: TimerMode.pomodoro,
          focusMinutes: 25,
          shortBreakMinutes: 5,
          longBreakMinutes: 15,
          longBreakInterval: 4,
          targetFocusRounds: 1,
        ),
      ),
      TimerTemplate(
        id: builtinDeepWork,
        name: '深度工作',
        builtin: true,
        sortOrder: 1,
        createdAt: epoch.add(const Duration(minutes: 1)),
        config: const TaskTimerConfig(
          mode: TimerMode.pomodoro,
          focusMinutes: 50,
          shortBreakMinutes: 10,
          longBreakMinutes: 20,
          longBreakInterval: 2,
          targetFocusRounds: 1,
        ),
      ),
      TimerTemplate(
        id: builtinReading,
        name: '短时阅读',
        builtin: true,
        sortOrder: 2,
        createdAt: epoch.add(const Duration(minutes: 2)),
        config: const TaskTimerConfig(
          mode: TimerMode.pomodoro,
          focusMinutes: 15,
          shortBreakMinutes: 5,
          longBreakMinutes: 10,
          longBreakInterval: 4,
          targetFocusRounds: 1,
        ),
      ),
    ];
  }

  final String id;
  final String name;
  final TaskTimerConfig config;

  /// 内置模板不能删除，只能改参数
  final bool builtin;

  final int sortOrder;
  final DateTime createdAt;

  /// 概览文案：「专注 25 · 短休 5 · 长休 15 · 4 轮」
  String get summary {
    final TaskTimerConfig c = config;
    if (c.mode == TimerMode.stopwatch) {
      return '正计时';
    }
    if (c.mode == TimerMode.countdown) {
      return '倒计时 ${c.countdownMinutes} 分钟';
    }
    return '专注 ${c.focusMinutes} · 短休 ${c.shortBreakMinutes} · '
        '长休 ${c.longBreakMinutes} · ${c.longBreakInterval} 轮';
  }

  TimerTemplate copyWith({
    String? name,
    TaskTimerConfig? config,
    int? sortOrder,
  }) {
    return TimerTemplate(
      id: id,
      name: name ?? this.name,
      config: config ?? this.config,
      builtin: builtin,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'name': name,
      'builtin': builtin,
      'sortOrder': sortOrder,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'config': config.toJson(),
    };
  }

  static TimerTemplate? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final Object? id = json['id'];
    final Object? name = json['name'];
    if (id is! String || id.isEmpty || name is! String || name.trim().isEmpty) {
      return null;
    }
    final Object? rawConfig = json['config'];
    if (rawConfig is! Map) {
      return null;
    }
    final Object? createdAt = json['createdAt'];
    return TimerTemplate(
      id: id,
      name: name.trim(),
      builtin: json['builtin'] == true,
      sortOrder: json['sortOrder'] is int ? json['sortOrder']! as int : 0,
      createdAt: createdAt is String
          ? (DateTime.tryParse(createdAt)?.toLocal() ?? DateTime.now())
          : DateTime.now(),
      config: TaskTimerConfig.fromJson(rawConfig),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is TimerTemplate &&
        other.id == id &&
        other.name == name &&
        other.builtin == builtin &&
        other.sortOrder == sortOrder &&
        other.config == config;
  }

  @override
  int get hashCode => Object.hash(id, name, builtin, sortOrder, config);
}
