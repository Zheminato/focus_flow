import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/search/r2/search_index.dart';
import 'package:focus_flow/features/search/r2/search_overlay.dart';

const plan = SearchTarget(SearchSource.plan, 'p1');
const exception = SearchTarget(
  SearchSource.plan,
  'p2',
  seriesId: 'series',
  occurrenceKey: '2026-12-09',
);
const note = SearchTarget(SearchSource.inbox, 'same-key');
const timer = SearchTarget(SearchSource.timerTemplate, 'same-key');
const group = SearchTarget(SearchSource.timerGroup, 'tg1');
const milestone = SearchTarget(SearchSource.dateEvent, 'de1');

final docs = SearchIndex(const [
  SearchDocument(
    target: plan,
    title: 'Ｆｏｃｕｓ：考研复习计划',
    notes: '先做数学。',
    status: '未完成',
  ),
  SearchDocument(
    target: exception,
    title: '考研复习临时安排',
    notes: '月末考试',
    status: '已完成',
    keywords: '单次例外',
  ),
  SearchDocument(target: note, title: '随手记', notes: '考研，另有 R2！'),
  SearchDocument(target: timer, title: 'A 专注数学'),
  SearchDocument(target: group, title: 'B 专注小组'),
  SearchDocument(
    target: milestone,
    title: '纪念日',
    category: '生日',
    status: '已归档',
    archived: true,
  ),
]);

void main() {
  test('isolated index keeps ranking, filters and occurrence target', () async {
    final snapshot = List<SearchDocument>.unmodifiable([
      ...docs.query(SearchQuery('')),
      for (var i = 0; i < searchIndexWorkerThreshold; i++)
        SearchDocument(
          target: SearchTarget(SearchSource.inbox, 'background-$i'),
          title: '历史记录 $i',
          notes: '中文笔记和计划',
        ),
    ]);
    final expected = SearchIndex(snapshot);
    final actual = await prepareLargeSearchIndex(snapshot);
    for (final query in [
      SearchQuery('考研 复习'),
      SearchQuery('2026-12-09', sources: {SearchSource.plan}),
      SearchQuery(
        '',
        sources: {SearchSource.dateEvent},
        includeArchived: false,
      ),
      SearchQuery('历史记录', limit: 15),
    ]) {
      expect(
        actual.query(query).map((d) => d.target),
        expected.query(query).map((d) => d.target),
      );
    }
    expect(actual.query(SearchQuery('2026-12-09')).single.target, exception);
  });

  testWidgets('loading search cancels, ignores late result and handles error', (
    tester,
  ) async {
    final pending = Completer<SearchIndex>();
    var future = pending.future;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  showLoadingFocusFlowSearch(context, future, SearchHistory()),
              child: const Text('Search launcher'),
            ),
          ),
        ),
      ),
    );
    final button = find.text('Search launcher');
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    pending.complete(docs);
    await tester.pumpAndSettle();
    expect(find.byType(FocusFlowSearchDialog), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    final failure = Completer<SearchIndex>();
    future = failure.future;
    await tester.tap(button);
    failure.completeError(StateError('synthetic failure'));
    await tester.pumpAndSettle();
    expect(find.text('无法加载搜索'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('无法加载搜索'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  test(
    'Chinese substrings, Unicode punctuation, full-width and case normalize',
    () {
      expect(SearchIndex.normalize('ＡＢＣ【数学】、月末！'), 'abc 数学 月末');
      expect(docs.query(SearchQuery('FOCUS、考研')).single.target, plan);
      expect(docs.query(SearchQuery('考研 复习')).map((x) => x.target), [
        plan,
        exception,
      ]);
      expect(docs.query(SearchQuery('考研！r2')).single.target, note);
    },
  );

  test(
    'collection types, archived policy, state/category and occurrence identity',
    () {
      expect(docs.query(SearchQuery('')).map((d) => d.target).toSet(), {
        plan,
        exception,
        note,
        timer,
        group,
        milestone,
      });
      expect(
        docs.query(SearchQuery('计划', statuses: {'未完成'})).single.target,
        plan,
      );
      expect(
        docs.query(SearchQuery('生日', categories: {'生日'})).single.target,
        milestone,
      );
      expect(docs.query(SearchQuery('生日', includeArchived: false)), isEmpty);
      expect(
        docs
            .query(SearchQuery('专注', sources: {SearchSource.timerGroup}))
            .single
            .target,
        group,
      );
      expect(
        docs.query(SearchQuery('月末')).single.target.occurrenceKey,
        '2026-12-09',
      );
      expect(docs.query(SearchQuery('考研', limit: 1)).length, 1);
    },
  );

  test('matches occurrence identity but preserves the targeted instance', () {
    expect(docs.query(SearchQuery('2026-12-09')).single.target, exception);
    expect(docs.query(SearchQuery('单次例外')).single.target, exception);
  });

  testWidgets('status filters select exact state and expose archived records', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FocusFlowSearchDialog(index: docs, history: SearchHistory()),
        ),
      ),
    );
    await tester.tap(find.text('计划', findRichText: true).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '已完成'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey(exception)), findsOneWidget);
    expect(find.byKey(const ValueKey(plan)), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, '倒数日'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '已归档'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey(milestone)), findsOneWidget);
  });

  test('recent typed targets are deduplicated and missing records ignored', () {
    final missing = const SearchTarget(SearchSource.plan, 'gone');
    final history = SearchHistory(capacity: 3, recent: [note, note, timer]);
    history
      ..record(note)
      ..record(missing)
      ..record(exception);
    expect(history.recent, [exception, missing, note]);
    expect(docs.recent(history).map((d) => d.target), [exception, note]);
    expect(
      docs.recent(history, sources: {SearchSource.inbox}).single.target,
      note,
    );
  });

  testWidgets('groups a repeated plan and opens the exact instance', (
    tester,
  ) async {
    const template = SearchTarget(SearchSource.plan, 'series');
    const second = SearchTarget(
      SearchSource.plan,
      'p3',
      seriesId: 'series',
      occurrenceKey: '2026-12-10',
    );
    final index = SearchIndex(const [
      SearchDocument(
        target: template,
        planSeriesKey: 'series',
        title: 'Review',
      ),
      SearchDocument(target: exception, title: 'Review A', notes: 'first'),
      SearchDocument(target: second, title: 'Review B', notes: 'second'),
      SearchDocument(target: note, title: 'Review note'),
    ]);
    final buckets = groupSearchDocuments(index.query(SearchQuery('Review')));
    expect(buckets.first.map((d) => d.target), [template, exception, second]);
    expect(index.query(SearchQuery('second')).single.target, second);
    final history = SearchHistory();
    SearchTarget? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                selected = await showFocusFlowSearch(context, index, history);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Review');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-series-series')), findsOneWidget);
    expect(find.byKey(const ValueKey(second)), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(selected, second);
    expect(history.recent, [second]);
  });

  testWidgets('Ctrl+F selects the existing query without reopening', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FocusFlowSearchDialog(index: docs, history: SearchHistory()),
        ),
      ),
    );
    final field = find.byType(TextField);
    await tester.enterText(field, 'focus');
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final controller = tester.widget<TextField>(field).controller!;
    expect(controller.text, 'focus');
    expect(
      controller.selection,
      const TextSelection(baseOffset: 0, extentOffset: 5),
    );
    expect(find.byType(FocusFlowSearchDialog), findsOneWidget);
  });

  testWidgets('keyboard selection returns typed target and updates recent', (
    tester,
  ) async {
    final history = SearchHistory();
    SearchTarget? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () async {
                  selected = await showFocusFlowSearch(context, docs, history);
                },
                child: const Text('打开搜索'),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('打开搜索'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '专注');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(selected, group);
    expect(history.recent, [group]);
  });

  testWidgets(
    'IME composition does not submit and Escape restores previous focus',
    (tester) async {
      final history = SearchHistory(recent: [plan]);
      final before = FocusNode();
      addTearDown(before.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: TextButton(
                  autofocus: true,
                  focusNode: before,
                  onPressed: () => showFocusFlowSearch(context, docs, history),
                  child: const Text('打开搜索'),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(before.hasPrimaryFocus, isTrue);
      await tester.tap(find.text('打开搜索'));
      await tester.pumpAndSettle();
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'kao',
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange(start: 0, end: 3),
        ),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(FocusFlowSearchDialog), findsOneWidget);
      expect(history.recent, [plan]);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '考',
          selection: TextSelection.collapsed(offset: 1),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('搜索结果'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(FocusFlowSearchDialog), findsNothing);
      expect(before.hasPrimaryFocus, isTrue);
    },
  );
}
