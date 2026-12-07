import 'package:flutter/foundation.dart' show compute;

/// Searchable record families. App adapters own data access and navigation.
enum SearchSource { plan, inbox, timerTemplate, timerGroup, dateEvent }

class SearchTarget {
  const SearchTarget(this.source, this.id, {this.seriesId, this.occurrenceKey});

  final SearchSource source;
  final String id;
  final String? seriesId;
  final String? occurrenceKey;

  @override
  bool operator ==(Object other) =>
      other is SearchTarget &&
      other.source == source &&
      other.id == id &&
      other.seriesId == seriesId &&
      other.occurrenceKey == occurrenceKey;

  @override
  int get hashCode => Object.hash(source, id, seriesId, occurrenceKey);
}

class SearchDocument {
  const SearchDocument({
    required this.target,
    required this.title,
    this.notes = '',
    this.status = '',
    this.category = '',
    this.archived = false,
    this.keywords = '',
    this.planSeriesKey,
  });

  final SearchTarget target;
  final String title;
  final String notes;
  final String status;
  final String category;
  final bool archived;
  final String keywords;

  /// Grouping identity, independent of the exact target opened from search.
  final String? planSeriesKey;
}

/// Build display buckets without substituting a series template for a matching
/// occurrence. The first ranked result fixes each bucket's position.
List<List<SearchDocument>> groupSearchDocuments(List<SearchDocument> ranked) {
  final groups = <List<SearchDocument>>[];
  final bySeries = <String, List<SearchDocument>>{};
  for (final document in ranked) {
    final key = document.target.source == SearchSource.plan
        ? document.planSeriesKey ?? document.target.seriesId
        : null;
    if (key == null || key.isEmpty) {
      groups.add([document]);
    } else {
      final group = bySeries.putIfAbsent(key, () {
        final items = <SearchDocument>[];
        groups.add(items);
        return items;
      });
      group.add(document);
    }
  }
  return List.unmodifiable(groups.map(List<SearchDocument>.unmodifiable));
}

class SearchQuery {
  SearchQuery(
    this.text, {
    Set<SearchSource> sources = const {},
    Set<String> statuses = const {},
    Set<String> categories = const {},
    this.includeArchived = true,
    this.limit = 60,
  }) : sources = Set.unmodifiable(sources),
       statuses = Set.unmodifiable(statuses),
       categories = Set.unmodifiable(categories);

  final String text;

  /// Empty filters mean all values. Multiple values within a filter are ORed.
  final Set<SearchSource> sources;
  final Set<String> statuses;
  final Set<String> categories;
  final bool includeArchived;
  final int limit;
}

/// Direct builds are quicker for ordinary collections; long histories move
/// Unicode folding and deduplication off the desktop UI isolate.
const searchIndexWorkerThreshold = 2048;

Future<SearchIndex> prepareLargeSearchIndex(List<SearchDocument> documents) =>
    compute(
      _createSearchIndex,
      documents,
      debugLabel: 'focusflow-search-index',
    );

SearchIndex _createSearchIndex(List<SearchDocument> documents) =>
    SearchIndex(documents);

class SearchIndex {
  SearchIndex(Iterable<SearchDocument> documents)
    : _rows = List<_SearchRow>.unmodifiable(
        {for (final d in documents) d.target: _SearchRow(d)}.values,
      );

  final List<_SearchRow> _rows;

  static final _separator = RegExp(r'[\p{P}\p{Z}\s]+', unicode: true);
  static final _fullWidthAscii = RegExp(r'[！-～]');

  /// Preserve Chinese/Unicode characters as substrings without requiring a
  /// tokenizer. Fold punctuation and full-width ASCII so IME variants match.
  static String normalize(String input) => input
      .replaceAllMapped(
        _fullWidthAscii,
        (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xfee0),
      )
      .toLowerCase()
      .replaceAll(_separator, ' ')
      .trim();

  List<SearchDocument> query(SearchQuery query) {
    if (query.limit <= 0) return const [];
    final text = normalize(query.text);
    final tokens = text.isEmpty ? const <String>[] : text.split(' ').toSet();
    final statuses = query.statuses.map(normalize).toSet();
    final categories = query.categories.map(normalize).toSet();
    final matches = <({int rank, _SearchRow row})>[];
    for (final row in _rows) {
      final d = row.document;
      if (!query.includeArchived && d.archived ||
          query.sources.isNotEmpty &&
              !query.sources.contains(d.target.source) ||
          statuses.isNotEmpty && !statuses.contains(row.status) ||
          categories.isNotEmpty && !categories.contains(row.category)) {
        continue;
      }
      if (!tokens.every(
        (token) =>
            row.title.contains(token) ||
            row.notes.contains(token) ||
            row.status.contains(token) ||
            row.category.contains(token) ||
            row.keywords.contains(token),
      )) {
        continue;
      }
      final rank =
          (text.isEmpty
              ? 0
              : row.title == text
              ? 1000
              : row.title.startsWith(text)
              ? 500
              : row.title.contains(text)
              ? 250
              : 0) +
          10 * tokens.where(row.title.contains).length +
          tokens.where(row.notes.contains).length;
      matches.add((rank: rank, row: row));
    }
    matches.sort((a, b) {
      var order = b.rank.compareTo(a.rank);
      if (order != 0) return order;
      order = a.row.title.compareTo(b.row.title);
      if (order != 0) return order;
      final x = a.row.document.target;
      final y = b.row.document.target;
      order = x.source.index.compareTo(y.source.index);
      if (order != 0) return order;
      order = x.id.compareTo(y.id);
      if (order != 0) return order;
      order = (x.seriesId ?? '').compareTo(y.seriesId ?? '');
      return order != 0
          ? order
          : (x.occurrenceKey ?? '').compareTo(y.occurrenceKey ?? '');
    });
    return List.unmodifiable(
      matches.take(query.limit).map((m) => m.row.document),
    );
  }

  List<SearchDocument> recent(
    SearchHistory history, {
    Set<SearchSource> sources = const {},
  }) {
    final byTarget = {for (final r in _rows) r.document.target: r.document};
    return List.unmodifiable(
      history.recent
          .where((t) => sources.isEmpty || sources.contains(t.source))
          .map((t) => byTarget[t])
          .nonNulls,
    );
  }
}

class _SearchRow {
  _SearchRow(this.document)
    : title = SearchIndex.normalize(document.title),
      notes = SearchIndex.normalize(document.notes),
      status = SearchIndex.normalize(document.status),
      category = SearchIndex.normalize(document.category),
      keywords = SearchIndex.normalize(
        [document.keywords, document.target.occurrenceKey ?? ''].join(' '),
      );

  final SearchDocument document;
  final String title;
  final String notes;
  final String status;
  final String category;
  final String keywords;
}

/// Recent *opened records*, not raw queries. Snapshot can be stored by shell
/// preferences if wanted; the index itself does not read or write anything.
class SearchHistory {
  SearchHistory({this.capacity = 12, Iterable<SearchTarget> recent = const []})
    : _recent = recent.toSet().take(capacity < 0 ? 0 : capacity).toList();

  final int capacity;
  final List<SearchTarget> _recent;
  List<SearchTarget> get recent => List.unmodifiable(_recent);

  void record(SearchTarget target) {
    if (capacity <= 0) return;
    _recent
      ..remove(target)
      ..insert(0, target);
    if (_recent.length > capacity) {
      _recent.removeRange(capacity, _recent.length);
    }
  }

  void clear() => _recent.clear();
}
