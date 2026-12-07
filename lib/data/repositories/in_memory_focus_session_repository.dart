import '../../shared/models/focus_session.dart';
import 'focus_session_repository.dart';

/// [FocusSessionRepository] 的内存实现（测试与演示用）。
class InMemoryFocusSessionRepository implements FocusSessionRepository {
  InMemoryFocusSessionRepository([
    List<FocusSession> seed = const <FocusSession>[],
  ]) : _sessions = List<FocusSession>.of(seed);

  final List<FocusSession> _sessions;

  @override
  List<FocusSession> readAll() => List<FocusSession>.unmodifiable(_sessions);

  @override
  void insert(FocusSession session) {
    if (exists(session.id)) {
      return;
    }
    _sessions.add(session);
  }

  @override
  bool exists(String id) => _sessions.any((FocusSession s) => s.id == id);
}
