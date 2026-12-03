import 'dart:async';

import 'package:sqflite/sqflite.dart';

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
    final DatabaseFactory effectiveFactory = factory ?? databaseFactory;
    final String targetPath = path ?? await _defaultPath(effectiveFactory);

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

    // 自愈：老库里存在「user_version 已经是 4，但表 / 列还没建全」的半个库。
    // sqflite 只在 oldVersion < version 时回调 onUpgrade，版本号相同就什么都不做，
    // 于是查询 plan_tags 会直接抛 no such table —— 用户看到的是白屏。
    // 所以每次打开都做一次幂等补齐，代价是几十毫秒的 PRAGMA 查询。
    await ensureSchemaAndColumns(db);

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
  }

  /// 建表 + 补列 + 建索引，全部幂等。用于修正「版本号到了但结构没跟上」的老库。
  ///
  /// 三步的顺序不能换：
  /// 1. 建表：`CREATE TABLE IF NOT EXISTS`，已存在的表原样保留；
  /// 2. 补列：`ALTER TABLE ADD COLUMN` 重复执行会报错，所以先问 `PRAGMA table_info`；
  /// 3. 建索引：索引建在列上，必须等补列做完，否则「老表缺列」会让
  ///    `CREATE INDEX` 直接抛 no such column。
  static Future<void> ensureSchemaAndColumns(Database db) async {
    final List<String> createTable = <String>[];
    final List<String> createIndex = <String>[];
    for (final String statement in kSchemaStatements) {
      final String head = statement.trimLeft().toUpperCase();
      if (head.startsWith('CREATE TABLE')) {
        createTable.add(statement);
      } else if (head.startsWith('CREATE INDEX')) {
        createIndex.add(statement);
      }
    }

    for (final String statement in createTable) {
      await db.execute(statement);
    }

    for (final List<String> statements in kUpgradeStatements.values) {
      for (final String statement in statements) {
        final RegExpMatch? match = _alterColumnPattern.firstMatch(
          statement.trim(),
        );
        if (match == null) {
          continue;
        }
        final String table = match.group(1)!;
        final String column = match.group(2)!;
        final String definition = match.group(3)!;
        final List<Map<String, Object?>> info = await db.rawQuery(
          'PRAGMA table_info($table)',
        );
        // 表本身都不存在时交给建表那一步，不在这里瞎 ALTER
        if (info.isEmpty) {
          continue;
        }
        final bool exists = info.any(
          (Map<String, Object?> row) => row['name'] == column,
        );
        if (exists) {
          continue;
        }
        await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
      }
    }

    for (final String statement in createIndex) {
      await db.execute(statement);
    }
  }

  /// 匹配 `ALTER TABLE <表> ADD COLUMN <列> <定义>`，用于从升级语句里
  /// 反推出「这张表应该有这一列」，不必再手写一份列清单。
  static final RegExp _alterColumnPattern = RegExp(
    r'^ALTER\s+TABLE\s+(\w+)\s+ADD\s+COLUMN\s+(\w+)\s+(.+)$',
    caseSensitive: false,
  );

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
