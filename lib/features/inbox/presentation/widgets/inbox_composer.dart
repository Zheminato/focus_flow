import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../shared/utils/feedback.dart';
import '../../../../shared/widgets/app_card.dart';

/// 收集箱输入区：随手记录一个想法。
class InboxComposer extends StatefulWidget {
  const InboxComposer({super.key, required this.onSubmit});

  final ValueChanged<String> onSubmit;

  @override
  State<InboxComposer> createState() => _InboxComposerState();
}

class _InboxComposerState extends State<InboxComposer> {
  final TextEditingController _controller = TextEditingController();
  bool _hasText = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String text = _controller.text.trim();
    if (text.isEmpty) {
      return;
    }
    widget.onSubmit(text);
    _controller.clear();
    FocusScope.of(context).unfocus();
    setState(() => _hasText = false);
    showAppToast(context, CopyScope.of(context).inboxAddedToast);
  }

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);

    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      showShadow: false,
      child: Column(
        children: <Widget>[
          TextField(
            controller: _controller,
            minLines: 1,
            maxLines: 4,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            onChanged: (String value) {
              final bool hasText = value.trim().isNotEmpty;
              if (hasText != _hasText) {
                setState(() => _hasText = hasText);
              }
            },
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              color: palette.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: copy.inboxHint,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  copy.inboxComposerNote,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.3,
                    color: palette.textTertiary,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: _hasText ? _submit : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: Text(copy.inboxSubmit),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
