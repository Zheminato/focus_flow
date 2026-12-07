import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/round_back_button.dart';

class SyncConflictsPage extends StatefulWidget {
  const SyncConflictsPage({super.key});

  @override
  State<SyncConflictsPage> createState() => _SyncConflictsPageState();
}

class _SyncConflictsPageState extends State<SyncConflictsPage> {
  List<Map<String, Object?>> _items = <Map<String, Object?>>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await AppScope.of(context).syncConflicts();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _resolve(String id, bool useRemote) async {
    await AppScope.of(context).resolveSyncConflict(id, useRemote: useRemote);
    if (!mounted) return;
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(CopyScope.of(context).conflictResolved)),
      );
    }
  }

  String _pretty(String raw) {
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(raw));
    } catch (_) {
      return raw;
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = CopyScope.of(context);
    return Scaffold(
      body: AppPage(
        children: <Widget>[
          const Align(alignment: Alignment.centerLeft, child: RoundBackButton()),
          const SizedBox(height: 16),
          PageHeader(title: copy.conflictsTitle, subtitle: '${_items.length}'),
          const SizedBox(height: 18),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_items.isEmpty)
            EmptyState(icon: Icons.check_circle_outline, title: copy.conflictEmpty, message: '')
          else
            for (final Map<String, Object?> item in _items)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('${item['entity']} · ${item['entity_id']}', style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 12),
                      Text(copy.conflictLocal, style: Theme.of(context).textTheme.labelLarge),
                      const SizedBox(height: 4),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        color: Theme.of(context).colorScheme.surfaceContainerHighest,
                        child: SelectableText(_pretty(item['local_json'] as String? ?? 'null')),
                      ),
                      const SizedBox(height: 12),
                      Text(copy.conflictRemote, style: Theme.of(context).textTheme.labelLarge),
                      const SizedBox(height: 4),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        color: Theme.of(context).colorScheme.surfaceContainerHighest,
                        child: SelectableText(_pretty(item['remote_json'] as String? ?? 'null')),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          OutlinedButton(
                            onPressed: () => _resolve(item['id'] as String, false),
                            child: Text(copy.keepLocal),
                          ),
                          const SizedBox(width: 10),
                          FilledButton(
                            onPressed: () => _resolve(item['id'] as String, true),
                            child: Text(copy.useRemote),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
