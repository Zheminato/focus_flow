import 'package:flutter/services.dart';

/// 与原生「通知栏计时 / 桌面小组件」通信的通道。
///
/// 所有方法都吞掉平台异常：非 Android 平台、单元测试、或原生侧还没注册通道时，
/// 最坏结果只是没有通知，计时本身照常工作。
class TimerSurfaceChannel {
  const TimerSurfaceChannel({
    this.notification = const MethodChannel('focus_flow/timer_notification'),
    this.widget = const MethodChannel('focus_flow/widget'),
  });

  final MethodChannel notification;

  final MethodChannel widget;

  /// 推送通知状态；传 null 表示撤掉通知
  Future<void> pushNotification(Map<String, Object?>? state) async {
    try {
      if (state == null) {
        await notification.invokeMethod<void>('clear');
      } else {
        await notification.invokeMethod<void>('sync', state);
      }
    } catch (_) {
      // 没有原生侧：忽略
    }
  }

  /// 推送小组件显示状态
  Future<void> pushWidget(Map<String, Object?> state) async {
    try {
      await widget.invokeMethod<void>('sync', state);
    } catch (_) {
      // 没有原生侧：忽略
    }
  }

  /// 原生通知/组件通道是否可用（测试与非 Android 平台为 false）。
  Future<bool> nativeAvailable() async {
    try {
      return await notification.invokeMethod<bool>('platformReady') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 通知权限是否已经具备（Android 13 以下恒为 true，除非用户整体关掉通知）
  Future<bool> notificationsEnabled() async {
    try {
      final bool? value = await notification.invokeMethod<bool>(
        'permissionStatus',
      );
      return value ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 请求通知权限，返回请求后的状态
  Future<bool> requestPermission() async {
    try {
      final bool? value = await notification.invokeMethod<bool>(
        'requestPermission',
      );
      return value ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 跳到系统通知设置
  Future<void> openSettings() async {
    try {
      await notification.invokeMethod<void>('openSettings');
    } catch (_) {
      // 忽略
    }
  }

  /// 冷启动时原生侧攒下的待执行操作（用户点了通知按钮，但应用恰好没运行）
  Future<String?> consumePendingAction() async {
    try {
      return await notification.invokeMethod<String>('consumePendingAction');
    } catch (_) {
      return null;
    }
  }

  /// 点计划提醒进来时带的计划 id
  Future<String?> consumePendingPlanId() async {
    try {
      return await notification.invokeMethod<String>('consumePendingPlanId');
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // 重要事件：计时结束 / 计划提醒（V1.1.0）
  // ---------------------------------------------------------------------------

  /// 立刻发一条「计时结束」的基本通知。
  ///
  /// 到点反馈是「主动震动 + 通知栏基本通知」，不依赖系统悬浮横幅——
  /// 各厂商 ROM 对横幅的限制差异太大，应用不强求。震动由原生侧直接
  /// 驱动马达，通知被拒或渠道被静音也照震。
  Future<void> showTimerEnd({
    required String title,
    required String text,
    required String bigText,
  }) async {
    try {
      await notification.invokeMethod<void>('showTimerEnd', <String, Object?>{
        'title': title,
        'text': text,
        'bigText': bigText,
      });
    } catch (_) {
      // 没有原生侧：忽略
    }
  }

  /// 安排一次「到点就响」的系统闹钟（进程被杀也有效）。
  ///
  /// [at] 为空表示取消。
  Future<void> scheduleTimerEnd({
    DateTime? at,
    String title = '',
    String text = '',
    String bigText = '',
  }) async {
    try {
      await notification.invokeMethod<void>(
        'scheduleTimerEnd',
        <String, Object?>{
          'at': at?.millisecondsSinceEpoch ?? 0,
          'title': title,
          'text': text,
          'bigText': bigText,
        },
      );
    } catch (_) {
      // 忽略
    }
  }

  /// 撤掉「已经排上的到点系统闹钟」。
  ///
  /// **只动闹钟，不动通知栏里那条已发出的完成通知。**
  /// 到点之后状态同步会立刻调到这里，如果顺手把通知也撤了，用户就只剩震动、
  /// 通知栏什么都没有——V1.1.0 的真实故障原因。
  Future<void> cancelTimerEnd() async {
    try {
      await notification.invokeMethod<void>('cancelTimerEnd');
    } catch (_) {
      // 忽略
    }
  }

  /// 清掉上一轮留在通知栏的「到点」通知（开始新一轮计时时调用）。
  Future<void> dismissTimerEndNotification() async {
    try {
      await notification.invokeMethod<void>('dismissTimerEnd');
    } catch (_) {
      // 忽略
    }
  }

  /// 安排一条计划提醒
  Future<void> schedulePlanReminder({
    required int id,
    required DateTime at,
    required String title,
    required String text,
    required String bigText,
    required String planId,
  }) async {
    try {
      await notification.invokeMethod<void>(
        'schedulePlanReminder',
        <String, Object?>{
          'id': id,
          'at': at.millisecondsSinceEpoch,
          'title': title,
          'text': text,
          'bigText': bigText,
          'planId': planId,
        },
      );
    } catch (_) {
      // 忽略
    }
  }

  Future<void> cancelPlanReminder(int id) async {
    try {
      await notification.invokeMethod<void>(
        'cancelPlanReminder',
        <String, Object?>{'id': id},
      );
    } catch (_) {
      // 忽略
    }
  }

  Future<void> cancelAllPlanReminders() async {
    try {
      await notification.invokeMethod<void>('cancelAllPlanReminders');
    } catch (_) {
      // 忽略
    }
  }

  /// 是否拿到了精确闹钟权限（Android 12 以下恒为 true）
  Future<bool> exactAlarmStatus() async {
    try {
      return await notification.invokeMethod<bool>('exactAlarmStatus') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openExactAlarmSettings() async {
    try {
      await notification.invokeMethod<void>('openExactAlarmSettings');
    } catch (_) {
      // 忽略
    }
  }

  /// 某个通知渠道当前的重要性（-1 = 不存在 / 系统不支持）
  Future<int> channelImportance(String channelId) async {
    try {
      return await notification.invokeMethod<int>(
            'channelImportance',
            <String, Object?>{'channelId': channelId},
          ) ??
          -1;
    } catch (_) {
      return -1;
    }
  }

  /// 监听原生回传：`onAction` 是暂停 / 继续 / 结束 / 打开，
  /// `onPermissionResult` 是系统权限弹窗的结果，
  /// `onTimerEnded` / `onPlanReminder` 是闹钟到点时的应用内提示。
  void listen({
    required void Function(String action) onAction,
    void Function(bool granted)? onPermissionResult,
    void Function(Map<String, Object?> data)? onTimerEnded,
    void Function(Map<String, Object?> data)? onPlanReminder,
  }) {
    notification.setMethodCallHandler((MethodCall call) async {
      switch (call.method) {
        case 'onAction':
          final Object? action = call.arguments;
          if (action is String) {
            onAction(action);
          }
        case 'permissionResult':
          if (onPermissionResult != null && call.arguments is bool) {
            onPermissionResult(call.arguments! as bool);
          }
        case 'onTimerEnded':
          if (onTimerEnded != null && call.arguments is Map) {
            onTimerEnded(_asMap(call.arguments));
          }
        case 'onPlanReminder':
          if (onPlanReminder != null && call.arguments is Map) {
            onPlanReminder(_asMap(call.arguments));
          }
      }
    });
  }

  static Map<String, Object?> _asMap(Object? value) {
    if (value is! Map) {
      return const <String, Object?>{};
    }
    return value.map<String, Object?>(
      (Object? key, Object? item) => MapEntry<String, Object?>('$key', item),
    );
  }
}
