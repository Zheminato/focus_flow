import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import 'focus_flow_database.dart';

/// Only installed after the Windows preview has opened its isolated SQLite
/// profile. The platform store is never read, even on open or decode failure.
final class PreviewPreferencesStore extends SharedPreferencesStorePlatform {
  PreviewPreferencesStore(this._database);

  final FocusFlowDatabase _database;
  static const _namespace = 'preview.pref:';
  static final _defaultFilter = PreferencesFilter(prefix: 'flutter.');

  @override
  Future<Map<String, Object>> getAll() =>
      getAllWithParameters(GetAllParameters(filter: _defaultFilter));

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    final result = <String, Object>{};
    final rows = await _database.db.query(
      'app_kv',
      columns: ['key', 'value'],
      where: 'substr(key, 1, ?) = ?',
      whereArgs: [_namespace.length, _namespace],
    );
    for (final row in rows) {
      final key = (row['key']! as String).substring(_namespace.length);
      if (!_matches(parameters.filter, key)) continue;
      try {
        final decoded = jsonDecode(row['value']! as String);
        if (decoded is List && decoded.every((entry) => entry is String)) {
          result[key] = decoded.cast<String>().toList();
        } else if (decoded is num || decoded is String || decoded is bool) {
          result[key] = decoded;
        }
      } on FormatException {
        // Preserve the raw row for diagnosis; an invalid preference is not
        // a reason to overwrite, reset, or fall back to production settings.
      }
    }
    return result;
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    await writeIn(_database.db, key, value);
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    await _database.removeValue('$_namespace$key');
    return true;
  }

  @override
  Future<bool> clear() =>
      clearWithParameters(ClearParameters(filter: _defaultFilter));

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async {
    await _database.db.transaction((transaction) async {
      final rows = await transaction.query(
        'app_kv',
        columns: ['key'],
        where: 'substr(key, 1, ?) = ?',
        whereArgs: [_namespace.length, _namespace],
      );
      for (final row in rows) {
        final storedKey = row['key']! as String;
        final key = storedKey.substring(_namespace.length);
        if (_matches(parameters.filter, key)) {
          await transaction.delete(
            'app_kv',
            where: 'key = ?',
            whereArgs: [storedKey],
          );
        }
      }
    });
    return true;
  }

  /// Applies one allowlisted preference within the caller's database transaction.
  static Future<void> writeIn(
    DatabaseExecutor executor,
    String key,
    Object value,
  ) async {
    await executor.insert('app_kv', {
      'key': '$_namespace$key',
      'value': jsonEncode(value),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<void> removeIn(DatabaseExecutor executor, String key) async {
    await executor.delete(
      'app_kv',
      where: 'key = ?',
      whereArgs: ['$_namespace$key'],
    );
  }

  bool _matches(PreferencesFilter filter, String key) =>
      key.startsWith(filter.prefix) &&
      (filter.allowList?.contains(key) ?? true);
}
