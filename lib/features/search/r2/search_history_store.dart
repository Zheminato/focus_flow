import 'dart:convert';

import '../../../data/database/focus_flow_database.dart';
import 'search_index.dart';

/// Recent visits are local to this installation. We never store queries,
/// titles, notes, or any user-visible text in the history value.
class SearchHistoryStore {
  const SearchHistoryStore(this.database);

  final FocusFlowDatabase database;
  static const storageKey = 'r2_search_recent_v1';
  static const _capacity = 12;

  Future<SearchHistory> load() async {
    try {
      final raw = await database.readValue(storageKey);
      if (raw == null || raw.length > 40000) return SearchHistory();
      final data = jsonDecode(raw);
      if (data is! List) return SearchHistory();
      return SearchHistory(
        capacity: _capacity,
        recent: data.take(_capacity).map(_target).nonNulls,
      );
    } catch (_) {
      // Corrupt optional history must not disable search.
      return SearchHistory();
    }
  }

  Future<void> save(SearchHistory history) async {
    try {
      await database.writeValue(
        storageKey,
        jsonEncode([
          for (final target in history.recent.take(_capacity))
            [
              target.source.name,
              target.id,
              target.seriesId,
              target.occurrenceKey,
            ],
        ]),
      );
    } catch (_) {
      // A navigation choice does not depend on persisting local UI history.
    }
  }

  static SearchTarget? _target(Object? value) {
    if (value is! List || value.length != 4) return null;
    final id = value[1];
    final series = value[2];
    final occurrence = value[3];
    final source = SearchSource.values
        .where((s) => s.name == value[0])
        .firstOrNull;
    if (source == null ||
        id is! String ||
        id.isEmpty ||
        id.length > 1024 ||
        (series != null && (series is! String || series.length > 1024)) ||
        (occurrence != null &&
            (occurrence is! String || occurrence.length > 32))) {
      return null;
    }
    return SearchTarget(
      source,
      id,
      seriesId: series as String?,
      occurrenceKey: occurrence as String?,
    );
  }
}
