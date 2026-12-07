import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/features/search/r2/search_history_store.dart';
import 'package:focus_flow/features/search/r2/search_index.dart';

void main() {
  test(
    'recent visits are bounded, survive restart, and skip invalid records',
    () async {
      final dir = await Directory.systemTemp.createTemp('focusflow-history-');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/history.db';
      final first = await FocusFlowDatabase.open(path: path);
      const selected = SearchTarget(
        SearchSource.plan,
        'plan-1',
        seriesId: 'series-1',
        occurrenceKey: '2027-01-04',
      );
      try {
        final store = SearchHistoryStore(first);
        final history = await store.load();
        expect(history.recent, isEmpty);
        history.record(selected);
        for (var index = 0; index < 20; index++) {
          history.record(SearchTarget(SearchSource.dateEvent, 'event-$index'));
        }
        history.record(selected);
        await store.save(history);
      } finally {
        await first.close();
      }
      final second = await FocusFlowDatabase.open(path: path);
      addTearDown(second.close);
      final store = SearchHistoryStore(second);
      final loaded = await store.load();
      expect(loaded.recent, hasLength(12));
      expect(loaded.recent.first, selected);
      final index = SearchIndex([
        const SearchDocument(target: selected, title: 'Not stored in history'),
        const SearchDocument(
          target: SearchTarget(SearchSource.dateEvent, 'event-18'),
          title: 'A date',
        ),
      ]);
      expect(index.recent(loaded).map((d) => d.target.id), [
        'plan-1',
        'event-18',
      ]);
      expect(
        await second.readValue(SearchHistoryStore.storageKey),
        isNot(contains('Not stored in history')),
      );
      await second.writeValue(SearchHistoryStore.storageKey, 'malformed');
      expect((await store.load()).recent, isEmpty);
    },
    skip: !Platform.isWindows,
  );
}
