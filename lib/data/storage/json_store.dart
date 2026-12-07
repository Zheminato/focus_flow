/// V0.4.0 的轻量本地存储。
///
/// 为什么不用 SQLite：V0.5 才做正式数据层，本版本只需要「重启之后任务、配置、
/// 任务组不要丢」，用一个 key 存一份 JSON 就够，且迁移成本低。
///
/// 三个原则：
/// 1. **整体读写**：一个 key 存一份完整文档，要么整份成功要么整份丢弃，
///    不会出现「一半新一半旧」的错位；
/// 2. **不按秒写**：只在增删改时落盘，计时数据仍走 V0.3.1 的 `active_timer`；
/// 3. **坏数据不炸**：解析失败返回 null，由调用方决定是否用演示数据兜底。
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 当前数据格式版本。
///
/// 1 = V0.3.x（内存数据，没有存过）；
/// 2 = V0.4.0（待办 / 收集箱 / 任务组 / 任务组进度）。
const int kCurrentSchemaVersion = 2;

/// 一个 key 存一个列表的 JSON 文档。
class JsonListStore<T> {
  JsonListStore({
    required this.key,
    required Map<String, Object?> Function(T value) toJson,
    required T? Function(Object? json) fromJson,
    Future<SharedPreferences>? preferences,
  }) : _encode = toJson,
       _decode = fromJson,
       _preferences = preferences ?? SharedPreferences.getInstance();

  final String key;
  final Map<String, Object?> Function(T value) _encode;
  final T? Function(Object? json) _decode;
  final Future<SharedPreferences> _preferences;

  /// 写入串行化：连续操作时后一次不会覆盖前一次的结果
  Future<void> _chain = Future<void>.value();

  /// 读取全部条目。
  ///
  /// 返回 null 表示「这个 key 还没有数据」或「数据不可用」，
  /// 调用方可以据此决定是否写入首次的演示数据。
  Future<List<T>?> read() async {
    try {
      final SharedPreferences prefs = await _preferences;
      final String? raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) {
        return null;
      }
      final Object? decoded = jsonDecode(raw);
      final Object? items = decoded is Map ? decoded['items'] : decoded;
      if (items is! List) {
        return null;
      }
      final List<T> result = <T>[];
      for (final Object? item in items) {
        final T? value = _decode(item);
        // 单条坏了就跳过，不影响其余条目
        if (value != null) {
          result.add(value);
        }
      }
      return result;
    } catch (_) {
      // 存储不可用或 JSON 损坏：当作没有数据，应用照常启动
      return null;
    }
  }

  /// 覆盖写入（异步执行，不阻塞调用方）
  void write(List<T> values) {
    final String payload = jsonEncode(<String, Object?>{
      'schemaVersion': kCurrentSchemaVersion,
      'items': values.map(_encode).toList(growable: false),
    });
    _chain = _chain.then((_) async {
      try {
        final SharedPreferences prefs = await _preferences;
        await prefs.setString(key, payload);
      } catch (_) {
        // 写失败最坏的结果是下次启动读到旧数据，不影响当前操作
      }
    });
  }

  /// 等待已有写入落地（测试与「退后台前确保已保存」时使用）
  Future<void> flush() => _chain;
}

/// 一个 key 存单个对象的 JSON 文档（任务组执行进度用）。
class JsonObjectStore<T> {
  JsonObjectStore({
    required this.key,
    required Map<String, Object?> Function(T value) toJson,
    required T? Function(Object? json) fromJson,
    Future<SharedPreferences>? preferences,
  }) : _encode = toJson,
       _decode = fromJson,
       _preferences = preferences ?? SharedPreferences.getInstance();

  final String key;
  final Map<String, Object?> Function(T value) _encode;
  final T? Function(Object? json) _decode;
  final Future<SharedPreferences> _preferences;

  Future<void> _chain = Future<void>.value();

  Future<T?> read() async {
    try {
      final SharedPreferences prefs = await _preferences;
      final String? raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) {
        return null;
      }
      final Object? decoded = jsonDecode(raw);
      final Object? payload = decoded is Map && decoded.containsKey('data')
          ? decoded['data']
          : decoded;
      return _decode(payload);
    } catch (_) {
      return null;
    }
  }

  void write(T value) {
    final String payload = jsonEncode(<String, Object?>{
      'schemaVersion': kCurrentSchemaVersion,
      'data': _encode(value),
    });
    _chain = _chain.then((_) async {
      try {
        final SharedPreferences prefs = await _preferences;
        await prefs.setString(key, payload);
      } catch (_) {}
    });
  }

  void clear() {
    _chain = _chain.then((_) async {
      try {
        final SharedPreferences prefs = await _preferences;
        await prefs.remove(key);
      } catch (_) {}
    });
  }

  Future<void> flush() => _chain;
}

/// 存储 key 集中在这里，避免各处写字符串写错。
class StorageKeys {
  const StorageKeys._();

  static const String tasks = 'focus_flow.tasks';
  static const String notes = 'focus_flow.notes';
  static const String plans = 'focus_flow.plans';
  static const String taskGroups = 'focus_flow.task_groups';

  /// V0.4.0 的活动计时状态（V0.5.0 起迁移到数据库的 app_kv 表）
  static const String activeTimer = 'focus_flow.active_timer';
  static const String activeGroupRun = 'focus_flow.active_group_run';
  static const String dataVersion = 'focus_flow.data_version';
}
