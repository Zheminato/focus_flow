import '../../shared/models/inbox_note.dart';
import '../storage/json_store.dart';
import 'note_repository.dart';

/// [NoteRepository] 的本地持久化实现，装配方式与 [PrefsTaskRepository] 一致。
class PrefsNoteRepository implements NoteRepository {
  PrefsNoteRepository._(this._store, this._notes);

  static Future<PrefsNoteRepository> load({
    required List<InboxNote> Function() seed,
    JsonListStore<InboxNote>? store,
  }) async {
    final JsonListStore<InboxNote> effective =
        store ??
        JsonListStore<InboxNote>(
          key: StorageKeys.notes,
          toJson: _encode,
          fromJson: InboxNote.fromJson,
        );
    final List<InboxNote>? loaded = await effective.read();
    if (loaded != null) {
      return PrefsNoteRepository._(effective, List<InboxNote>.of(loaded));
    }
    final List<InboxNote> seeded = seed();
    effective.write(seeded);
    return PrefsNoteRepository._(effective, List<InboxNote>.of(seeded));
  }

  final JsonListStore<InboxNote> _store;
  final List<InboxNote> _notes;

  static Map<String, Object?> _encode(InboxNote value) => value.toJson();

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
    _store.write(_notes);
  }

  @override
  void update(InboxNote note) {
    final int index = _notes.indexWhere((InboxNote item) => item.id == note.id);
    if (index == -1) {
      return;
    }
    _notes[index] = note;
    _store.write(_notes);
  }

  @override
  bool delete(String id) {
    final int index = _notes.indexWhere((InboxNote note) => note.id == id);
    if (index == -1) {
      return false;
    }
    _notes.removeAt(index);
    _store.write(_notes);
    return true;
  }

  Future<void> flush() => _store.flush();
}
