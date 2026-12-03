import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_palette.dart';

/// 页头右侧的搜索入口：默认就是一个小圆圈。
///
/// 计划页的页头一行要放下标题、搜索、同步三个东西，常驻一个长条搜索框
/// 会把标题挤到换行。所以默认只占一个圆钮的位置，点开才展开成整条搜索栏
/// （见 [HeaderSearchField]），收起后页面高度立刻还回来。
class HeaderSearchButton extends StatelessWidget {
  const HeaderSearchButton({super.key, required this.onTap, this.size = 36});

  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    return SizedBox(
      width: size,
      height: size,
      child: IconButton(
        tooltip: MaterialLocalizations.of(context).searchFieldLabel,
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        icon: Icon(
          Icons.search_rounded,
          size: 19,
          color: palette.textSecondary,
        ),
        onPressed: onTap,
      ),
    );
  }
}

/// 展开后的搜索长条：占满一行，右侧带收起按钮。
class HeaderSearchField extends StatelessWidget {
  const HeaderSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClose,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    return Row(
      children: <Widget>[
        Expanded(
          child: SizedBox(
            height: 40,
            child: TextField(
              controller: controller,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: onChanged,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: palette.cardSubtle,
                hintText: hint,
                hintStyle: TextStyle(fontSize: 13, color: palette.textTertiary),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 17,
                  color: palette.textTertiary,
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 34,
                  minHeight: 34,
                ),
                suffixIcon: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: controller,
                  builder: (BuildContext context, TextEditingValue value, _) {
                    if (value.text.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 30,
                      ),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 15,
                        color: palette.textTertiary,
                      ),
                      onPressed: () {
                        controller.clear();
                        onChanged('');
                      },
                    );
                  },
                ),
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 30,
                  minHeight: 30,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide(color: palette.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide(color: palette.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          visualDensity: VisualDensity.compact,
          icon: Icon(
            Icons.keyboard_arrow_up_rounded,
            size: 20,
            color: palette.textSecondary,
          ),
          onPressed: onClose,
        ),
      ],
    );
  }
}
