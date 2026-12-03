import 'package:sqflite/sqflite.dart';

import '../../shared/models/tag.dart';
import '../database/focus_flow_database.dart';
import '../database/write_queue.dart';
import '../sync/sync_change_log.dart';
import 'tag_repository.dart';

/// [TagRepository] 的 SQLite 实现。
///
/// 只写 `tags` 表；`plan_tags` / `task_tags` 由各自的实体仓储随实体维护。
class SqliteTagRepository implements TagRepository {
  SqliteTagRepository._(this._database, this._tags);

  static Future<SqliteTagRepository> load(FocusFlowDatabase database) async {
    final List<Tag> tags = <Tag>[];
    final List<Map<String, Object?>> rows = await database.db.query(
      'tags',
      orderBy: 'sort_order ASC',
    );
    for (final Map<String, Object?> row in rows) {
      final Tag? tag = _fromRow(row);
      if (tag != null) {
        tags.add(tag);
      }
    }
    return SqliteTagRepository._(database, tags);
  }

  final FocusFlowDatabase _database;
  final List<Tag> _tags;
  final WriteQueue _writes = WriteQueue();

  @override
  List<Tag> readAll(TagScope scope) {
    final List<Tag> sorted = _tags
        .where((Tag tag) => tag.scope == scope)
        .toList()
      ..sort((Tag a, Tag b) => a.sortOrder.compareTo(b.sortOrder));
    return List<Tag>.unmodifiable(sorted);
  }

  @override
  List<Tag> readAllScopes() {
    final List<Tag> sorted = List<Tag>.of(_tags)
      ..sort((Tag a, Tag b) => a.sortOrder.compareTo(b.sortOrder));
    return List<Tag>.unmodifiable(sorted);
  }

  @override
  Tag? findById(String id) {
    for (final Tag tag in _tags) {
      if (tag.id == id) {
        return tag;
      }
    }
    return null;
  }

  @override
  Tag? findByName(String name, TagScope scope) {
    final String key = name.trim().toLowerCase();
    for (final Tag tag in _tags) {
      if (tag.scope == scope && tag.name.toLowerCase() == key) {
        return tag;
      }
    }
    return null;
  }

  @override
  void insert(Tag tag) {
    _tags.add(tag);
    _writes.add(() => _database.db.transaction((Transaction txn) async {
      await txn.insert(
        'tags',
        _toRow(tag),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await SyncChangeLog.upsert(
        txn,
        entity: 'tags',
        id: tag.id,
        payload: tag.toJson(),
      );
    }));
  }

  @override
  void update(Tag tag) {
    final int index = _tags.indexWhere((Tag item) => item.id == tag.id);
    if (index == -1) {
      return;
    }
    _tags[index] = tag;
    _writes.add(() => _database.db.transaction((Transaction txn) async {
      await txn.update(
        'tags',
        _toRow(tag),
        where: 'id = ?',
        whereArgs: <Object?>[tag.id],
      );
      await SyncChangeLog.upsert(
        txn,
        entity: 'tags',
        id: tag.id,
        payload: tag.toJson(),
      );
    }));
  }

  @override
  bool delete(String id) {
    final int index = _tags.indexWhere((Tag item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _tags.removeAt(index);
    _writes.add(() => _database.db.transaction((Transaction txn) async {
      // 关联行显式清掉：不依赖 PRAGMA foreign_keys 是否开着
      await txn.delete('plan_tags', where: 'tag_id = ?', whereArgs: <Object?>[id]);
      await txn.delete('task_tags', where: 'tag_id = ?', whereArgs: <Object?>[id]);
      await txn.delete('tags', where: 'id = ?', whereArgs: <Object?>[id]);
      await SyncChangeLog.delete(txn, entity: 'tags', id: id);
    }));
    return true;
  }

  Future<void> flush() => _writes.flush();

  Future<void> reload() async {
    final SqliteTagRepository fresh = await load(_database);
    _tags
      ..clear()
      ..addAll(fresh._tags);
  }

  Future<void> replaceAllIn(Transaction txn, List<Tag> tags) async {
    await txn.delete('tags');
    for (final Tag tag in tags) {
      await txn.insert(
        'tags',
        _toRow(tag),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  static Map<String, Object?> _toRow(Tag tag) {
    return <String, Object?>{
      'id': tag.id,
      'name': tag.name,
      'color': tag.color,
      'scope': tag.scope.name,
      'sort_order': tag.sortOrder,
      'created_at': tag.createdAt.millisecondsSinceEpoch,
    };
  }

  static Tag? _fromRow(Map<String, Object?> row) {
    final Object? id = row['id'];
    final Object? name = row['name'];
    if (id is! String || id.isEmpty || name is! String) {
      return null;
    }
    final Object? color = row['color'];
    final Object? createdAt = row['created_at'];
    final Object? order = row['sort_order'];
    return Tag(
      id: id,
      name: name,
      color: color is int ? color : Tag.defaultColors.first,
      scope: Tag.scopeOf(row['scope']),
      sortOrder: order is int ? order : 0,
      createdAt: createdAt is int
          ? DateTime.fromMillisecondsSinceEpoch(createdAt)
          : DateTime.now(),
    );
  }
}
