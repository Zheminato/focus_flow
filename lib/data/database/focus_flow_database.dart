import 'dart:async';
import 'dart:io';

import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

import 'database_schema.dart';

/// FocusFlow 的 SQLite 数据库入口。
///
/// 只做三件事：打开、建表 / 升级、提供简单的键值读写。
/// 具体业务表的增删改查都在各自的 `Sqlite*Repository` 里，
/// Widget 层永远拿不到 [Database] 对象。
class FocusFlowDatabase {
  FocusFlowDatabase._(this.db, this.path);

  /// 数据库文件名
  static const String fileName = 'focus_flow.db';

  /// 底层连接。仅限 `data/` 与 `features/*/data/` 层使用。
  final Database db;

  /// 数据库文件路径（内存库为 `:memory:`）
  final String path;

  bool _closed = false;

  /// 打开（或首次创建）数据库。
  ///
  /// [factory] / [path] 主要给测试用：测试传入 `databaseFactoryFfi` 与内存路径，
  /// 正式运行走平台默认实现与默认数据库目录。
  static Future<FocusFlowDatabase> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    final bool windows = factory == null && Platform.isWindows;
    if (windows) sqfliteFfiInit();
    final DatabaseFactory effectiveFactory =
        factory ?? (windows ? databaseFactoryFfi : databaseFactory);
    final String targetPath =
        path ??
        (windows ? await _windowsPath() : await _defaultPath(effectiveFactory));

    final Database db = await effectiveFactory.openDatabase(
      targetPath,
      options: OpenDatabaseOptions(
        version: kDatabaseVersion,
        onConfigure: (Database db) async {
          // 外键约束默认是关的，删计时项时要把它的计时配置一起带走
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (Database db, int version) async {
          for (final String statement in kSchemaStatements) {
            await db.execute(statement);
          }
        },
        onUpgrade: (Database db, int from, int to) async {
          for (int version = from + 1; version <= to; version++) {
            for (final String statement
                in kUpgradeStatements[version] ?? const <String>[]) {
              await db.execute(statement);
            }
          }
          // 兜底：升级后再跑一遍幂等的建表语句，补齐老库里缺失的表 / 索引，
          // 避免出现「版本号上去了但表没建全」的半个库。
          await ensureSchema(db);
        },
      ),
    );

    return FocusFlowDatabase._(db, targetPath);
  }

  /// 打开一个内存数据库（测试用，进程结束即消失）。
  static Future<FocusFlowDatabase> openInMemory({
    required DatabaseFactory factory,
  }) {
    return open(factory: factory, path: inMemoryDatabasePath);
  }

  /// 补齐缺失的表与索引（幂等）。
  static Future<void> ensureSchema(Database db) async {
    for (final String statement in kSchemaStatements) {
      await db.execute(statement);
    }
    // CREATE IF NOT EXISTS cannot add a column to an existing v3 table.
    // Check the table shape so repair and partially upgraded backups are safe.
    final columns = await db.rawQuery('PRAGMA table_info(plans)');
    if (!columns.any((column) => column['name'] == 'planner_metadata')) {
      await db.execute('ALTER TABLE plans ADD COLUMN planner_metadata TEXT');
    }
    // V5 adds measured focus placement; do not manufacture it for old rows.
    final sessionColumns = await db.rawQuery(
      'PRAGMA table_info(focus_sessions)',
    );
    if (!sessionColumns.any(
      (column) => column['name'] == 'activity_intervals',
    )) {
      await db.execute(
        'ALTER TABLE focus_sessions ADD COLUMN activity_intervals TEXT',
      );
    }
  }

  static Future<String> _windowsPath() async {
    final String? override = Platform.environment['FOCUSFLOW_DATA_DIR'];
    final String? localAppData = Platform.environment['LOCALAPPDATA'];
    final String separator = Platform.pathSeparator;
    if ((override == null || override.isEmpty) &&
        (localAppData == null || localAppData.isEmpty)) {
      throw StateError('No Windows app data directory is available');
    }
    final String appPath = (override != null && override.isNotEmpty)
        ? override
        : '$localAppData${separator}FocusFlow';
    final Directory appDirectory = await Directory(appPath)
        .create(recursive: true);
    return '${appDirectory.path}$separator$fileName';
  }

  static Future<String> _defaultPath(DatabaseFactory factory) async {
    final String base = await factory.getDatabasesPath();
    return base.endsWith('/') ? '$base$fileName' : '$base/$fileName';
  }

  /// 读一个键值对，没有时返回 null
  Future<String?> readValue(String key) async {
    final List<Map<String, Object?>> rows = await db.query(
      'app_kv',
      columns: <String>['value'],
      where: 'key = ?',
      whereArgs: <Object?>[key],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    final Object? value = rows.first['value'];
    return value is String ? value : null;
  }

  /// 写一个键值对（覆盖）
  Future<void> writeValue(String key, String value) async {
    await db.insert('app_kv', <String, Object?>{
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// 删除一个键值对
  Future<void> removeValue(String key) async {
    await db.delete('app_kv', where: 'key = ?', whereArgs: <Object?>[key]);
  }

  /// 表里有多少行（迁移校验用）
  Future<int> countRows(String table) async {
    final List<Map<String, Object?>> rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM $table',
    );
    final Object? count = rows.isEmpty ? null : rows.first['c'];
    return count is int ? count : 0;
  }

  /// 关闭连接（测试与热重启时调用）
  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    await db.close();
  }
}

/// app_kv 里用到的键名集中在这里，避免各处手写字符串写错。
class DatabaseKeys {
  const DatabaseKeys._();

  /// 活动计时状态（含计时集进度）的 JSON
  static const String activeTimer = 'active_timer';

  /// 旧版 SharedPreferences 数据已迁移完成的标记，值为迁移版本号
  static const String legacyMigrated = 'legacy_migrated';

  /// 首次安装的演示数据是否已经写过
  static const String seeded = 'seeded';
}
