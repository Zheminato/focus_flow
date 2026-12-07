import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../shared/models/inbox_note.dart';
import '../../../shared/models/plan_entry.dart';
import '../../../shared/utils/feedback.dart';
import '../../../shared/widgets/adaptive_editor_route.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/progress.dart';
import '../../../shared/widgets/theme_toggle_button.dart';
import '../../plans/presentation/widgets/plan_editor_sheet.dart';
import '../../plans/presentation/widgets/planner_interactions.dart';
import 'widgets/inbox_composer.dart';
import 'widgets/inbox_note_card.dart';

/// 收集箱：先收纳，再整理。
class InboxPage extends StatelessWidget {
  const InboxPage({super.key});

  void _deleteNote(BuildContext context, AppState state, InboxNote note) {
    final AppCopy copy = CopyScope.of(context);
    final InboxNote? removed = state.removeNote(note.id);
    if (removed == null) {
      return;
    }
    showAppToast(
      context,
      copy.inboxDeletedToast,
      actionLabel: copy.undo,
      onAction: () => state.restoreNote(removed),
    );
  }

  /// 整理：一条随手记的念头变成一条计划。
  ///
  /// 弹出的就是计划页那个「添加计划」弹窗，只是「要做什么」已经填好、
  /// 仍然可以改；选好日期时间提交，笔记才从收集箱移走（不是复制一份），
  /// 并允许整体撤销，免得误点一下把内容弄丢。
  Future<void> _promoteNote(
    BuildContext context,
    AppState state,
    InboxNote note,
  ) async {
    if (PlannerInteractions.r2IntakeEnabled) {
      await PlannerInteractions(context).openInboxPromotion(note);
      return;
    }
    final AppCopy copy = CopyScope.of(context);
    PlanEntry? created;

    await showAdaptiveEditor<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        return PlanEditorSheet(
          initialDay: state.today,
          initialTitle: note.content,
          onSubmit: (PlanEditorResult result) {
            created = state.createPlan(
              title: result.title,
              at: result.at,
              note: result.note,
              quadrant: result.quadrant,
              schedule: result.schedule,
              deadline: result.deadline,
              deadlineHasTime: result.deadlineHasTime,
            );
          },
        );
      },
    );

    final PlanEntry? plan = created;
    // 关掉弹窗等于放弃：笔记原样留在收集箱
    if (plan == null || !context.mounted) {
      return;
    }
    final InboxNote? removed = state.removeNote(note.id);
    if (removed == null) {
      return;
    }
    showAppToast(
      context,
      copy.inboxPromotedToast,
      actionLabel: copy.undo,
      onAction: () {
        state.deletePlan(plan.id);
        state.restoreNote(removed);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final List<InboxNote> notes = state.notes;

    Widget noteCard(InboxNote note) {
      return InboxNoteCard(
        note: note,
        today: state.today,
        onDelete: () => _deleteNote(context, state, note),
        onPromote: () => _promoteNote(context, state, note),
      );
    }

    return AppPage(
      children: <Widget>[
        PageHeader(
          title: copy.inboxTitle,
          subtitle: copy.inboxSubtitle,
          trailing: const ThemeToggleButton(),
        ),
        const SizedBox(height: 20),
        InboxComposer(onSubmit: state.addNote),
        // V0.6.0 起收集箱不再往计时页整理：笔记是「想做但还没排的事」，
        // 整理的去处是计划页——排到具体哪天几点。
        const SizedBox(height: 24),
        SectionHeader(
          title: copy.inboxSectionTitle,
          badge: TagPill(label: copy.inboxCount(notes.length)),
        ),
        const SizedBox(height: 10),
        if (notes.isEmpty)
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: EmptyState(
              icon: Icons.inbox_rounded,
              title: copy.inboxEmptyTitle,
              message: copy.inboxEmptyMessage,
            ),
          )
        else
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              // 平板上一条笔记横着拉满会很难扫读，改成两列；
              // 按奇偶分列，保证顺序仍然是「先左后右」地读。
              final bool twoColumns = constraints.maxWidth >= 720;
              if (!twoColumns) {
                return Column(
                  children: <Widget>[
                    for (final InboxNote note in notes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: noteCard(note),
                      ),
                  ],
                );
              }
              final List<InboxNote> left = <InboxNote>[];
              final List<InboxNote> right = <InboxNote>[];
              for (int i = 0; i < notes.length; i++) {
                (i.isEven ? left : right).add(notes[i]);
              }
              Widget column(List<InboxNote> items) => Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (final InboxNote note in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: noteCard(note),
                    ),
                ],
              );
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(child: column(left)),
                  const SizedBox(width: 12),
                  Expanded(child: column(right)),
                ],
              );
            },
          ),
      ],
    );
  }
}
