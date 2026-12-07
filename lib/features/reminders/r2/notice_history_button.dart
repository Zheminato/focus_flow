import 'package:material_ui/material_ui.dart';

import 'notice_ledger.dart';
import 'notice_projection.dart';
import 'reminder_runner.dart';

class R2NoticeHistoryButton extends StatefulWidget {
  const R2NoticeHistoryButton({
    super.key,
    required this.runner,
    required this.onOpen,
  });

  final R2ReminderRunner runner;
  final Future<void> Function(R2NoticeDestination) onOpen;

  @override
  State<R2NoticeHistoryButton> createState() => _R2NoticeHistoryButtonState();
}

class _R2NoticeHistoryButtonState extends State<R2NoticeHistoryButton> {
  late Future<List<R2NoticeHistoryEntry>> _recent;

  @override
  void initState() {
    super.initState();
    _recent = widget.runner.recentHistory();
    widget.runner.historyRevision.addListener(_reload);
  }

  @override
  void didUpdateWidget(covariant R2NoticeHistoryButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.runner != widget.runner) {
      oldWidget.runner.historyRevision.removeListener(_reload);
      widget.runner.historyRevision.addListener(_reload);
      _recent = widget.runner.recentHistory();
    }
  }

  @override
  void dispose() {
    widget.runner.historyRevision.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    final recent = widget.runner.recentHistory();
    setState(() {
      _recent = recent;
    });
  }

  Future<void> _open() async {
    final runner = widget.runner;
    final picked = await showDialog<R2NoticeHistoryEntry>(
      context: context,
      builder: (_) => _R2NoticeHistoryDialog(runner: runner),
    );
    if (picked == null || !mounted) return;
    try {
      await runner.markHistoryRead(picked.key);
    } catch (_) {
      // If persistence fails, the destination is still useful.
    }
    if (!mounted) return;
    await widget.onOpen((kind: picked.kind, id: picked.targetId, source: null));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _recent,
    builder: (context, snapshot) {
      final count = snapshot.data?.where((entry) => !entry.isRead).length ?? 0;
      return IconButton(
        key: const ValueKey('r2-notice-history'),
        onPressed: _open,
        tooltip: count == 0 ? '近期提醒' : '近期提醒：$count 条未读',
        icon: Badge(
          isLabelVisible: count > 0,
          child: const Icon(Icons.notifications_none_rounded, size: 19),
        ),
      );
    },
  );
}

class _R2NoticeHistoryDialog extends StatefulWidget {
  const _R2NoticeHistoryDialog({required this.runner});
  final R2ReminderRunner runner;

  @override
  State<_R2NoticeHistoryDialog> createState() => _R2NoticeHistoryDialogState();
}

class _R2NoticeHistoryDialogState extends State<_R2NoticeHistoryDialog> {
  bool _unreadOnly = false;
  bool _saving = false;
  String? _writeError;
  late Future<List<R2NoticeHistoryEntry>> _recent;

  @override
  void initState() {
    super.initState();
    _recent = widget.runner.recentHistory();
    widget.runner.historyRevision.addListener(_reload);
  }

  @override
  void dispose() {
    widget.runner.historyRevision.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    final recent = widget.runner.recentHistory();
    setState(() {
      _recent = recent;
    });
  }

  Future<void> _markRead([String? key]) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _writeError = null;
    });
    try {
      await widget.runner.markHistoryRead(key);
    } catch (_) {
      if (mounted) setState(() => _writeError = '暂无法更新已读状态，请重试。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('近期提醒'),
      content: SizedBox(
        width: 432,
        height: 340,
        child: FutureBuilder(
          future: _recent,
          builder: (context, snapshot) {
            final rows = snapshot.data;
            final unread = rows?.where((entry) => !entry.isRead).length ?? 0;
            final shown = rows
                ?.where((entry) => !_unreadOnly || !entry.isRead)
                .toList(growable: false);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '仅记录已交给系统的最近 100 条提醒，不含待发送提醒。',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    ChoiceChip(
                      label: const Text('全部'),
                      selected: !_unreadOnly,
                      onSelected: (_) => setState(() => _unreadOnly = false),
                    ),
                    ChoiceChip(
                      label: Text('未读 ($unread)'),
                      selected: _unreadOnly,
                      onSelected: (_) => setState(() => _unreadOnly = true),
                    ),
                    if (unread > 0)
                      TextButton(
                        onPressed: _saving ? null : () => _markRead(),
                        child: const Text('全部标为已读'),
                      ),
                  ],
                ),
                if (_writeError case final error?)
                  Text(error, style: TextStyle(color: theme.colorScheme.error)),
                const Divider(),
                Expanded(
                  child: switch (shown) {
                    null when snapshot.hasError => Center(
                      child: TextButton(
                        onPressed: _reload,
                        child: const Text('提醒记录无法读取，点击重试'),
                      ),
                    ),
                    null => const Center(child: CircularProgressIndicator()),
                    [] => Center(
                      child: Text(_unreadOnly ? '没有未读提醒' : '暂无近期提醒'),
                    ),
                    final items => ListView.separated(
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final entry = items[index];
                        final localizations = MaterialLocalizations.of(context);
                        final time =
                            '${localizations.formatShortDate(entry.deliveredAt)} '
                            '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(entry.deliveredAt), alwaysUse24HourFormat: true)}';
                        final type = entry.kind == R2NoticeKind.plan
                            ? '计划'
                            : '倒数日';
                        return ListTile(
                          title: Text(
                            entry.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: entry.isRead
                                ? null
                                : const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '$type · $time${entry.isRead ? '' : ' · 未读'}',
                          ),
                          leading: Icon(
                            entry.kind == R2NoticeKind.plan
                                ? Icons.event_note_outlined
                                : Icons.event_available_outlined,
                          ),
                          onTap: () => Navigator.pop(context, entry),
                          trailing: entry.isRead
                              ? null
                              : IconButton(
                                  tooltip: '标为已读',
                                  onPressed: _saving
                                      ? null
                                      : () => _markRead(entry.key),
                                  icon: const Icon(Icons.done_rounded),
                                ),
                        );
                      },
                    ),
                  },
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
