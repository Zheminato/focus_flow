import 'package:material_ui/material_ui.dart';

import '../../../../app/state/app_state.dart';
import '../../../../shared/models/plan_entry.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/utils/feedback.dart';
import '../../../timer/application/timer_scope.dart';

class OlderPlanBatchButton extends StatefulWidget {
  const OlderPlanBatchButton({
    super.key,
    required this.state,
    required this.plans,
    required this.clock,
  });

  final AppState state;
  final List<PlanEntry> plans;
  final DateTime Function() clock;

  @override
  State<OlderPlanBatchButton> createState() => _OlderPlanBatchButtonState();
}

extension _BatchCopy on OlderPlanBatchAction {
  String get label => switch (this) {
    OlderPlanBatchAction.complete => '标记完成',
    OlderPlanBatchAction.abandon => '放弃',
    OlderPlanBatchAction.skip => '跳过本次',
  };
}

class _OlderPlanBatchButtonState extends State<OlderPlanBatchButton> {
  bool _busy = false;

  Future<void> _open() async {
    if (_busy) return;
    final state = widget.state;
    final day = state.today;
    final scope = List<PlanEntry>.unmodifiable(widget.plans);
    final now = widget.clock();
    final timer = TimerScope.maybeOf(context);
    String? activePlanId() =>
        timer?.isLocked == true ? timer?.state.planLink?.planId : null;
    final activeAtPreview = activePlanId();
    List<PlanEntry> eligible(OlderPlanBatchAction action) => [
      for (final plan in scope)
        if (state.canBatchOlderPlan(
          plan,
          action,
          now: now,
          activePlanId: activeAtPreview,
        ))
          plan,
    ];
    var action = OlderPlanBatchAction.complete;
    setState(() => _busy = true);
    try {
      final confirmed = await showDialog<OlderPlanBatchAction>(
        context: context,
        builder: (modal) => StatefulBuilder(
          builder: (context, rebuild) {
            final selected = eligible(action);
            final excluded = scope.length - selected.length;
            return AlertDialog(
              title: const Text('批量处理往期未完成'),
              content: SizedBox(
                width: 440,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('仅处理这次列出的往期计划。今天的计划、已逾期组和历史记录不会改变。'),
                    const SizedBox(height: 8),
                    DropdownButton<OlderPlanBatchAction>(
                      key: const ValueKey('older-plan-batch-action'),
                      isExpanded: true,
                      value: action,
                      onChanged: (value) {
                        if (value != null) rebuild(() => action = value);
                      },
                      items: [
                        for (final option in OlderPlanBatchAction.values)
                          DropdownMenuItem(
                            value: option,
                            child: Text(option.label),
                          ),
                      ],
                    ),
                    Text('本次范围：${selected.length} 项'),
                    if (excluded > 0)
                      Text(
                        action == OlderPlanBatchAction.skip
                            ? '不处理 ${excluded} 项：跳过仅适用于未在专注中的固定重复实例。'
                            : '不处理 ${excluded} 项：完成后重复或正在专注的计划请单独处理。',
                      ),
                    if (selected.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final plan in selected)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2,
                                  ),
                                  child: Text(
                                    '${DateLabels.monthDay(plan.at.toLocal())} · ${plan.title}',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(modal),
                  child: const Text('取消'),
                ),
                FilledButton(
                  key: const ValueKey('older-plan-batch-confirm'),
                  onPressed: selected.isEmpty
                      ? null
                      : () => Navigator.pop(modal, action),
                  child: Text('确认${action.label}'),
                ),
              ],
            );
          },
        ),
      );
      if (!mounted || confirmed == null) return;
      final expected = eligible(confirmed);
      final committed = await state.commitOlderPlanBatch(
        expected: expected,
        action: confirmed,
        scopeDay: day,
        now: widget.clock(),
        activePlanId: activePlanId(),
      );
      if (!mounted) return;
      showAppToast(
        context,
        committed
            ? '已${confirmed.label} ${expected.length} 项'
            : '范围已变化或保存失败，未处理任何计划。请重新确认。',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      key: const ValueKey('older-plan-batch-open'),
      onPressed: _busy ? null : _open,
      child: const Text('批量处理'),
    ),
  );
}
