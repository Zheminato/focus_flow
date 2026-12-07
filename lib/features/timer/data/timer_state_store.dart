import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/timer_state.dart';

/// 活动计时状态的本地存储。
///
/// 只存「当前这一个正在进行的计时」：开始、暂停、继续、结束、重置、
/// 阶段切换、应用退到后台时各写一次，不按秒写入。
abstract interface class TimerStateStore {
  /// 读取上次保存的状态；没有或解析失败返回 null
  Future<Map<String, Object?>?> read();

  /// 覆盖写入
  Future<void> write(Map<String, Object?> data);

  /// 清除（计时归零、状态无意义时使用）
  Future<void> clear();
}

/// SharedPreferences 实现。
///
/// 存成一个 JSON 字符串而不是十几个散落的 key：
/// 读取时要么整体成功、要么整体丢弃，不会出现「一半新、一半旧」的错位状态。
class PrefsTimerStateStore implements TimerStateStore {
  PrefsTimerStateStore({Future<SharedPreferences>? preferences})
      : _preferences = preferences ?? SharedPreferences.getInstance();

  final Future<SharedPreferences> _preferences;

  @override
  Future<Map<String, Object?>?> read() async {
    try {
      final SharedPreferences prefs = await _preferences;
      final String? raw = prefs.getString(TimerState.storageKey);
      if (raw == null || raw.isEmpty) {
        return null;
      }
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      return decoded.map<String, Object?>(
        (Object? key, Object? value) => MapEntry<String, Object?>('$key', value),
      );
    } catch (_) {
      // 存储不可用或数据损坏：当作没有保存过，应用照常启动
      return null;
    }
  }

  @override
  Future<void> write(Map<String, Object?> data) async {
    try {
      final SharedPreferences prefs = await _preferences;
      await prefs.setString(TimerState.storageKey, jsonEncode(data));
    } catch (_) {
      // 写失败不影响当前计时，只是下次启动无法恢复
    }
  }

  @override
  Future<void> clear() async {
    try {
      final SharedPreferences prefs = await _preferences;
      await prefs.remove(TimerState.storageKey);
    } catch (_) {
      // 忽略：清理失败最坏的结果只是下次启动读到旧数据（会被合法性校验挡掉）
    }
  }
}

/// 内存实现，供自动化测试使用。
class InMemoryTimerStateStore implements TimerStateStore {
  InMemoryTimerStateStore([this.data]);

  /// 当前保存的内容；可读可写，便于测试直接断言或模拟「数据被写坏」
  Map<String, Object?>? data;

  @override
  Future<Map<String, Object?>?> read() async => data;

  @override
  Future<void> write(Map<String, Object?> value) async => data = value;

  @override
  Future<void> clear() async => data = null;
}
