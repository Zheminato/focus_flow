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

  /// 监听原生回传：`onAction` 是暂停 / 继续 / 结束 / 打开，
  /// `onPermissionResult` 是系统权限弹窗的结果。
  void listen({
    required void Function(String action) onAction,
    void Function(bool granted)? onPermissionResult,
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
      }
    });
  }
}
