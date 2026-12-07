import 'package:material_ui/material_ui.dart';

import '../../../app/state/app_state.dart';
import '../../../shared/widgets/adaptive_editor_route.dart';
import '../../plans/r2/intake/commit_plan_draft.dart';
import '../../plans/r2/intake/plan_intake_panel.dart';
import 'quick_record_plan_session.dart';

/// An explicit optional continuation. Saving is performed only by the same
/// editor and business service as the normal create entries.
Future<bool> showQuickRecordEditor(
  BuildContext context,
  AppState state,
  QuickRecordHandoff seed,
) async =>
    await showAdaptiveEditor<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _QuickRecordEditor(state: state, seed: seed),
    ) ??
    false;

class _QuickRecordEditor extends StatefulWidget {
  const _QuickRecordEditor({required this.state, required this.seed});

  final AppState state;
  final QuickRecordHandoff seed;

  @override
  State<_QuickRecordEditor> createState() => _QuickRecordEditorState();
}

class _QuickRecordEditorState extends State<_QuickRecordEditor> {
  bool _saving = false;

  Future<bool> _save(Future<bool> Function() persist) async {
    if (_saving) return false;
    setState(() => _saving = true);
    bool saved;
    try {
      saved = await persist();
    } catch (_) {
      saved = false;
    }
    if (mounted) {
      setState(() => _saving = false);
      if (saved) Navigator.of(context).pop(true);
    }
    return saved;
  }

  @override
  Widget build(BuildContext context) {
    final seed = widget.seed;
    return PopScope(
      canPop: !_saving,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Expanded(child: Text('完善快捷记录')),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: '关闭并保留快捷记录草稿',
                  onPressed: _saving
                      ? null
                      : () => Navigator.of(context).pop(false),
                ),
              ],
            ),
            if (seed.unacceptedSchedule case final original?)
              SelectableText('尚未采用的安排时刻：$original'),
            PlanIntakePanel(
              now: seed.now,
              initialDraft: seed.draft,
              initiallySmart: seed.smart,
              autofocus: true,
              busy: _saving,
              onDraftChanged: (draft) => seed.draft = draft,
              onModeChanged: (smart) => seed.smart = smart,
              onCommit: (draft) => _save(
                () async =>
                    await commitR2PlanDraft(widget.state, draft) != null,
              ),
              onInbox: (raw) =>
                  _save(() => widget.state.saveRawIntakeToInbox(raw)),
            ),
          ],
        ),
      ),
    );
  }
}
