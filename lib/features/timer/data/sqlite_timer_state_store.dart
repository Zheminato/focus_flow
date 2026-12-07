import 'dart:convert';

import '../domain/timer_state.dart';
import 'timer_state_store.dart';
import '../../../data/database/focus_flow_database.dart';

/// 活动计时状态的 SQLite 存储。
///
/// 只存「当前这一个正在进行的计时」：开始、暂停、继续、结束、重置、
/// 阶段切换、应用退到后台时各写一次，不按秒写入。
///
/// 为什么还是一份 JSON：活动计时是个**单条、整体读写**的临时状态，
/// 拆成表既没有查询需求，也会丢掉「要么整体成功、要么整体丢弃」的特性。
/// 业务列表（计时项、计划、收集箱、历史记录）一律走独立的表。
class SqliteTimerStateStore implements TimerStateStore {
  SqliteTimerStateStore(this._database);

  final FocusFlowDatabase _database;

  @override
  Future<Map<String, Object?>?> read() async {
    try {
      final String? raw = await _database.readValue(DatabaseKeys.activeTimer);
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
      // 数据损坏：当作没有保存过，应用照常启动
      return null;
    }
  }

  @override
  Future<void> write(Map<String, Object?> data) async {
    try {
      await _database.writeValue(DatabaseKeys.activeTimer, jsonEncode(data));
    } catch (_) {
      // 写失败不影响当前计时，只是下次启动无法恢复
    }
  }

  @override
  Future<void> clear() async {
    try {
      await _database.removeValue(DatabaseKeys.activeTimer);
    } catch (_) {}
  }
}

/// 兼容入口：旧代码里按 [TimerState.storageKey] 拼 key 的地方继续可用。
const String kActiveTimerPrefsKey = TimerState.storageKey;
