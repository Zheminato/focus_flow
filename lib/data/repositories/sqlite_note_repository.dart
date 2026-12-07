import 'package:sqflite/sqflite.dart';

import '../../shared/models/inbox_note.dart';
import '../database/focus_flow_database.dart';
import '../database/write_queue.dart';
import '../sync/sync_change_log.dart';
import 'note_repository.dart';

/// [NoteRepository] 的 SQLite 实现（启动加载 + 写穿透）。
class SqliteNoteRepository implements NoteRepository {
  SqliteNoteRepository._(this._database, this._notes);

  static Future<SqliteNoteRepository> load(FocusFlowDatabase database) async {
    final List<Map<String, Object?>> rows = await _query(database);
    final List<InboxNote> notes = <InboxNote>[];
    for (final Map<String, Object?> row in rows) {
      final InboxNote? note = _fromRow(row);
      if (note != null) {
        notes.add(note);
      }
    }
    return SqliteNoteRepository._(database, notes);
  }

  static Future<List<Map<String, Object?>>> _query(FocusFlowDatabase database) {
    return database.db.query('inbox_notes', orderBy: 'created_at DESC');
  }

  final FocusFlowDatabase _database;
  final List<InboxNote> _notes;
  final WriteQueue _writes = WriteQueue();

  @override
  List<InboxNote> readAll() => List<InboxNote>.unmodifiable(_notes);

  @override
  InboxNote? findById(String id) {
    for (final InboxNote note in _notes) {
      if (note.id == id) {
        return note;
      }
    }
    return null;
  }

  @override
  void insert(InboxNote note) {
    _notes.add(note);
    _writes.add(
      () => _database.db.transaction((Transaction txn) async {
        await txn.insert(
          'inbox_notes',
          _toRow(note),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await SyncChangeLog.upsert(
          txn,
          entity: 'notes',
          id: note.id,
          payload: note.toJson(),
        );
      }),
    );
  }

  @override
  void update(InboxNote note) {
    final int index = _notes.indexWhere((InboxNote item) => item.id == note.id);
    if (index == -1) {
      return;
    }
    _notes[index] = note;
    _writes.add(
      () => _database.db.transaction((Transaction txn) async {
        await txn.update(
          'inbox_notes',
          _toRow(note),
          where: 'id = ?',
          whereArgs: <Object?>[note.id],
        );
        await SyncChangeLog.upsert(
          txn,
          entity: 'notes',
          id: note.id,
          payload: note.toJson(),
        );
      }),
    );
  }

  @override
  bool delete(String id) {
    final int index = _notes.indexWhere((InboxNote item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _notes.removeAt(index);
    _writes.add(
      () => _database.db.transaction((Transaction txn) async {
        await txn.delete(
          'inbox_notes',
          where: 'id = ?',
          whereArgs: <Object?>[id],
        );
        await SyncChangeLog.delete(txn, entity: 'notes', id: id);
      }),
    );
    return true;
  }

  Future<void> insertCommitted(InboxNote note) => _writes.submit(() async {
    await _database.db.transaction((tx) async {
      await tx.insert(
        'inbox_notes',
        _toRow(note),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      await SyncChangeLog.upsert(
        tx,
        entity: 'notes',
        id: note.id,
        payload: note.toJson(),
      );
    });
    if (findById(note.id) == null) _notes.add(note);
  });

  bool usesDatabase(FocusFlowDatabase db) => identical(_database, db);

  Future<T> enqueuePromotion<T>(Future<T> Function() operation) =>
      _writes.submit(operation);

  void publishPromotedNote(InboxNote original) {
    final index = _notes.indexWhere((note) => note == original);
    if (index >= 0) _notes.removeAt(index);
  }

  void publishRestoredNote(InboxNote note) {
    if (findById(note.id) == null) _notes.add(note);
  }

  Future<void> flush() => _writes.flush();

  /// 数据被整体替换后重新读一遍内存镜像
  Future<void> reload() async {
    final List<Map<String, Object?>> rows = await _query(_database);
    _notes.clear();
    for (final Map<String, Object?> row in rows) {
      final InboxNote? note = _fromRow(row);
      if (note != null) {
        _notes.add(note);
      }
    }
  }

  /// 在自己的事务里清空并重写（导入备份用，不单独提交）
  Future<void> replaceAllIn(Transaction txn, List<InboxNote> items) async {
    await txn.delete('inbox_notes');
    for (final InboxNote note in items) {
      await txn.insert(
        'inbox_notes',
        _toRow(note),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await SyncChangeLog.upsert(
        txn,
        entity: 'notes',
        id: note.id,
        payload: note.toJson(),
      );
    }
  }

  static Map<String, Object?> _toRow(InboxNote note) {
    return <String, Object?>{
      'id': note.id,
      'content': note.content,
      'created_at': note.createdAt.millisecondsSinceEpoch,
      'category': note.category,
    };
  }

  static InboxNote? _fromRow(Map<String, Object?> row) {
    final Object? id = row['id'];
    final Object? content = row['content'];
    final Object? createdAt = row['created_at'];
    if (id is! String ||
        id.isEmpty ||
        content is! String ||
        createdAt is! int) {
      return null;
    }
    return InboxNote(
      id: id,
      content: content,
      createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
      category: row['category'] is String ? row['category']! as String : '想法',
    );
  }
}
