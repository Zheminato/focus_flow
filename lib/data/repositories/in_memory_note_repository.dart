import '../../shared/models/inbox_note.dart';
import 'note_repository.dart';

/// [NoteRepository] 的内存实现。
class InMemoryNoteRepository implements NoteRepository {
  InMemoryNoteRepository([List<InboxNote> seed = const <InboxNote>[]])
    : _notes = List<InboxNote>.of(seed);

  final List<InboxNote> _notes;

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
  }

  @override
  void update(InboxNote note) {
    final int index = _notes.indexWhere((InboxNote item) => item.id == note.id);
    if (index == -1) {
      return;
    }
    _notes[index] = note;
  }

  @override
  bool delete(String id) {
    final int index = _notes.indexWhere((InboxNote note) => note.id == id);
    if (index == -1) {
      return false;
    }
    _notes.removeAt(index);
    return true;
  }
}
