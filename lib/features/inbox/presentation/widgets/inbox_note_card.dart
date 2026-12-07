import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/models/inbox_note.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/progress.dart';

/// 收集箱中的一条记录。
class InboxNoteCard extends StatelessWidget {
  const InboxNoteCard({
    super.key,
    required this.note,
    required this.today,
    required this.onDelete,
    required this.onPromote,
  });

  final InboxNote note;
  final DateTime today;
  final VoidCallback onDelete;
  final VoidCallback onPromote;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);

    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 13, 8, 8),
      showShadow: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              note.content,
              style: TextStyle(
                fontSize: 13.3,
                height: 1.62,
                color: palette.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Icon(
                Icons.schedule_rounded,
                size: 12,
                color: palette.textTertiary,
              ),
              const SizedBox(width: 5),
              Text(
                DateLabels.relativeTime(note.createdAt, today),
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.3,
                  color: palette.textTertiary,
                ),
              ),
              const SizedBox(width: 10),
              TagPill(label: note.category),
              const Spacer(),
              TextButton.icon(
                onPressed: onPromote,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(
                  Icons.add_task_rounded,
                  size: 15,
                  color: palette.textSecondary,
                ),
                label: Text(
                  copy.inboxPromoteTooltip,
                  style: TextStyle(
                    fontSize: 11,
                    color: palette.textSecondary,
                  ),
                ),
              ),
              IconButton(
                onPressed: onDelete,
                tooltip: copy.inboxDeleteTooltip,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  color: palette.textTertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
