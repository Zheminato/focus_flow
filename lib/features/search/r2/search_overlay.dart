import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'search_index.dart';

/// Show in-app search without imposing a Shell or database dependency. The
/// caller resolves a typed selection and assigns destination focus. On cancel,
/// the previously focused control is restored if it still exists.
Future<SearchTarget?> showFocusFlowSearch(
  BuildContext context,
  SearchIndex index,
  SearchHistory history,
) => _showSearchDialog(
  context,
  (_) => FocusFlowSearchDialog(index: index, history: history),
);

Future<SearchTarget?> showLoadingFocusFlowSearch(
  BuildContext context,
  Future<SearchIndex> index,
  SearchHistory history,
) {
  // A worker may fail before Flutter mounts the dialog/FutureBuilder.
  // Attach immediately, while letting FutureBuilder show that same failure.
  index.ignore();
  return _showSearchDialog(
    context,
    (_) => FutureBuilder<SearchIndex>(
      future: index,
      builder: (context, state) {
        if (state.hasData) {
          return FocusFlowSearchDialog(
            index: state.requireData,
            history: history,
          );
        }
        final failed = state.hasError;
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(context).pop(),
          },
          child: Focus(
            autofocus: true,
            child: AlertDialog(
              title: Text(failed ? '无法加载搜索' : '正在准备搜索…'),
              content: failed
                  ? const Text('请关闭后重试。没有更改任何数据。')
                  : const LinearProgressIndicator(),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(failed ? '关闭' : '取消'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<SearchTarget?> _showSearchDialog(
  BuildContext context,
  WidgetBuilder builder,
) async {
  final prior = FocusManager.instance.primaryFocus;
  final target = await showDialog<SearchTarget>(
    context: context,
    builder: builder,
  );
  if (target == null && prior != null) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (prior.context?.mounted == true && prior.canRequestFocus) {
        prior.requestFocus();
      }
    });
  }
  return target;
}

class FocusFlowSearchDialog extends StatefulWidget {
  const FocusFlowSearchDialog({
    super.key,
    required this.index,
    required this.history,
  });

  final SearchIndex index;
  final SearchHistory history;

  @override
  State<FocusFlowSearchDialog> createState() => _FocusFlowSearchDialogState();
}

const _labels = <SearchSource, String>{
  SearchSource.plan: '计划',
  SearchSource.inbox: '随记',
  SearchSource.timerTemplate: '计时项',
  SearchSource.timerGroup: '计时集',
  SearchSource.dateEvent: '倒数日',
};

typedef _ResultRow = ({
  SearchDocument document,
  String? groupKey,
  int groupSize,
  bool header,
});

class _FocusFlowSearchDialogState extends State<FocusFlowSearchDialog> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode(debugLabel: 'focusflow-search-input');
  final _scroll = ScrollController();
  SearchSource? _source;
  String? _status;
  String _query = '';
  int _selected = 0;
  bool _composing = false;
  late List<SearchDocument> _documents;
  final _expanded = <String>{};

  List<_ResultRow> get _rows {
    final buckets = _query.trim().isEmpty
        ? _documents.map((document) => [document])
        : groupSearchDocuments(_documents);
    return [
      for (final group in buckets)
        if (group.length == 1)
          (document: group.first, groupKey: null, groupSize: 1, header: false)
        else ...[
          (
            document: group.first,
            groupKey: group.first.planSeriesKey ?? group.first.target.seriesId!,
            groupSize: group.length,
            header: true,
          ),
          if (_expanded.contains(
            group.first.planSeriesKey ?? group.first.target.seriesId,
          ))
            for (final document in group)
              (document: document, groupKey: null, groupSize: 1, header: false),
        ],
    ];
  }

  static const _rowHeight = 76.0;

  @override
  void initState() {
    super.initState();
    _documents = _find();
    _input.addListener(_onInput);
  }

  @override
  void didUpdateWidget(FocusFlowSearchDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.index, widget.index)) {
      _selected = 0;
      _documents = _find();
    }
  }

  Set<SearchSource> get _sources => _source == null ? const {} : {_source!};

  bool get _showsRecent => _query.trim().isEmpty && _status == null;

  List<String> get _statusOptions => switch (_source) {
    SearchSource.plan => const ['未完成', '已完成', '已放弃'],
    SearchSource.dateEvent => const ['使用中', '已归档'],
    _ => const [],
  };

  List<SearchDocument> _find() => _showsRecent
      ? widget.index.recent(widget.history, sources: _sources)
      : widget.index.query(
          SearchQuery(
            _query,
            sources: _sources,
            statuses: _status == null ? const {} : {_status!},
          ),
        );

  void _chooseStatus(String? value) {
    setState(() {
      _status = value;
      _selected = 0;
      _documents = _find();
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
    _inputFocus.requestFocus();
  }

  void _onInput() {
    final value = _input.value;
    final composing =
        value.isComposingRangeValid && !value.composing.isCollapsed;
    if (composing == _composing && (composing || _query == value.text)) return;
    setState(() {
      _composing = composing;
      if (!composing && _query != value.text) {
        _query = value.text;
        _selected = 0;
        _documents = _find();
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
    });
  }

  void _chooseSource(SearchSource? source) {
    setState(() {
      _source = source;
      _status = null;
      _selected = 0;
      _documents = _find();
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
    _inputFocus.requestFocus();
  }

  void _open(SearchTarget target) {
    if (_composing) return;
    widget.history.record(target);
    Navigator.of(context).pop(target);
  }

  void _activate(_ResultRow row, int index) {
    if (_composing) return;
    if (!row.header) {
      _open(row.document.target);
      return;
    }
    setState(() {
      _selected = index;
      final key = row.groupKey!;
      if (!_expanded.remove(key)) _expanded.add(key);
    });
    _inputFocus.requestFocus();
  }

  void _move(int delta) {
    final rows = _rows;
    if (rows.isEmpty) return;
    setState(() => _selected = (_selected + delta) % rows.length);
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final top = _selected * _rowHeight;
    final bottom = top + _rowHeight;
    if (top < position.pixels ||
        bottom > position.pixels + position.viewportDimension) {
      final offset = top < position.pixels
          ? top
          : bottom - position.viewportDimension;
      _scroll.jumpTo(offset.clamp(0.0, position.maxScrollExtent));
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    // Leave IME candidate selection and commit to the editing platform.
    if (_composing || event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape && event is KeyDownEvent) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF &&
        event is KeyDownEvent &&
        HardwareKeyboard.instance.isControlPressed) {
      _inputFocus.requestFocus();
      _input.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _input.text.length,
      );
      return KeyEventResult.handled;
    }
    if (!_inputFocus.hasPrimaryFocus) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      _move(key == LogicalKeyboardKey.arrowUp ? -1 : 1);
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        event is KeyDownEvent) {
      final rows = _rows;
      if (_selected < rows.length) _activate(rows[_selected], _selected);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _input.removeListener(_onInput);
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fonts = Theme.of(context).textTheme;
    final rows = _rows;
    return PopScope(
      canPop: !_composing,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onKey,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 610, maxHeight: 505),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const ValueKey('focusflow-search-input'),
                    autofocus: true,
                    focusNode: _inputFocus,
                    controller: _input,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: '搜索标题、备注、状态或类别',
                      suffixIcon: IconButton(
                        tooltip: '关闭搜索',
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final source in <SearchSource?>[
                          null,
                          ...SearchSource.values,
                        ])
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ChoiceChip(
                              label: Text(_labels[source] ?? '全部'),
                              selected: source == _source,
                              showCheckmark: false,
                              onSelected: (_) => _chooseSource(source),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_statusOptions.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final value in <String?>[
                            null,
                            ..._statusOptions,
                          ])
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: ChoiceChip(
                                label: Text(value ?? '全部状态'),
                                selected: value == _status,
                                showCheckmark: false,
                                onSelected: (_) => _chooseStatus(value),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(_showsRecent ? '最近访问' : '搜索结果', style: fonts.labelLarge),
                  const SizedBox(height: 6),
                  Expanded(
                    child: _documents.isEmpty
                        ? Center(
                            child: Text(_showsRecent ? '暂无访问记录' : '没有找到匹配内容'),
                          )
                        : ListView.builder(
                            key: const ValueKey('focusflow-search-results'),
                            controller: _scroll,
                            itemExtent: _rowHeight,
                            itemCount: rows.length,
                            itemBuilder: (context, i) {
                              final entry = rows[i];
                              final row = entry.document;
                              if (entry.header) {
                                final open = _expanded.contains(entry.groupKey);
                                return ListTile(
                                  key: ValueKey(
                                    'search-series-${entry.groupKey}',
                                  ),
                                  leading: const Icon(Icons.repeat_rounded),
                                  trailing: Icon(
                                    open
                                        ? Icons.expand_less
                                        : Icons.expand_more,
                                  ),
                                  selected: i == _selected,
                                  selectedTileColor: scheme.secondaryContainer,
                                  onTap: () => _activate(entry, i),
                                  title: Text(
                                    row.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '重复计划 · ${entry.groupSize} 个匹配',
                                  ),
                                );
                              }
                              final subtitle = [
                                _labels[row.target.source]!,
                                if (row.target.occurrenceKey
                                    case final occurrence?)
                                  occurrence,
                                if (row.archived) '已归档',
                                if (row.status.isNotEmpty) row.status,
                                if (row.category.isNotEmpty) row.category,
                                if (row.notes.isNotEmpty) row.notes,
                              ].join(' · ');
                              return ListTile(
                                key: ValueKey(row.target),
                                selected: i == _selected,
                                selectedTileColor: scheme.secondaryContainer,
                                onTap: () => _open(row.target),
                                title: Text(
                                  row.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
