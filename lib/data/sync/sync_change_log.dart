import 'dart:convert';

import 'package:sqflite/sqflite.dart';

/// 业务写入与同步变更记录的原子写入入口。
///
/// 所有 Repository 已经在自己的事务里调用这里；通知、小组件、WebDAV 均不得
/// 直接调用。这样不会出现「SQLite 成功了，但同步队列没记下来」。
class SyncChangeLog {
  SyncChangeLog._();

  /// 由同步配置在启动时注入；空值仅出现在单机测试中。
  static String deviceId = '';

  static int _nowMs() => DateTime.now().millisecondsSinceEpoch;

  static Future<void> upsert(
    Transaction txn, {
    required String entity,
    required String id,
    required Map<String, Object?> payload,
  }) async {
    final List<Map<String, Object?>> rows = await txn.rawQuery(
      'SELECT rev FROM sync_entities WHERE entity = ? AND id = ?',
      <Object?>[entity, id],
    );
    final int nextRev = (rows.isEmpty ? 0 : (rows.first['rev'] as int? ?? 0)) + 1;
    await txn.insert(
      'sync_entities',
      <String, Object?>{
        'entity': entity,
        'id': id,
        'rev': nextRev,
        'updated_at': _nowMs(),
        'deleted': 0,
        'origin': deviceId,
        'payload': jsonEncode(payload),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 删除不直接消失，而是写同事务 tombstone。
  static Future<void> delete(
    Transaction txn, {
    required String entity,
    required String id,
  }) async {
    final List<Map<String, Object?>> rows = await txn.rawQuery(
      'SELECT rev FROM sync_entities WHERE entity = ? AND id = ?',
      <Object?>[entity, id],
    );
    final int nextRev = (rows.isEmpty ? 0 : (rows.first['rev'] as int? ?? 0)) + 1;
    await txn.insert(
      'sync_entities',
      <String, Object?>{
        'entity': entity,
        'id': id,
        'rev': nextRev,
        'updated_at': _nowMs(),
        'deleted': 1,
        'origin': deviceId,
        'payload': null,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 导入 / 清空属于整体替换，旧队列不能在新数据里重放。
  static Future<void> reset(Transaction txn) async {
    await txn.delete('sync_entities');
  }
}
