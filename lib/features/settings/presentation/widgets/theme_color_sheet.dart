import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';

/// 自定义主题色弹层。
///
/// 只给「一个主色」：调色板里点一个，或者直接填 HEX。
/// 具体配色（浅色/深色、容器色、描边）全部由 Material 3 从这一个颜色派生，
/// 所以这里不需要让用户理解一堆色值。
class ThemeColorSheet extends StatefulWidget {
  const ThemeColorSheet({
    super.key,
    required this.initialColor,
    required this.onSubmit,
  });

  final Color initialColor;
  final ValueChanged<Color> onSubmit;

  @override
  State<ThemeColorSheet> createState() => _ThemeColorSheetState();
}

class _ThemeColorSheetState extends State<ThemeColorSheet> {
  late Color _selected = widget.initialColor;
  late final TextEditingController _hex = TextEditingController(
    text: _toHex(widget.initialColor),
  );
  bool _invalid = false;

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              copy.settingsThemeCustomTitle,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: _selected,
                    shape: BoxShape.circle,
                    border: Border.all(color: palette.border),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: TextField(
                    controller: _hex,
                    autocorrect: false,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      hintText: copy.settingsThemeHexHint,
                      errorText: _invalid ? copy.settingsThemeHexInvalid : null,
                    ),
                    onChanged: (String value) {
                      final Color? parsed = _parseHex(value);
                      setState(() {
                        _invalid = parsed == null;
                        if (parsed != null) {
                          _selected = parsed;
                        }
                      });
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                for (final Color color in _palette()) _Swatch(
                  color: color,
                  selected: color.toARGB32() == _selected.toARGB32(),
                  onTap: () => setState(() {
                    _selected = color;
                    _invalid = false;
                    _hex.text = _toHex(color);
                  }),
                ),
              ],
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  widget.onSubmit(_selected);
                  Navigator.of(context).pop();
                },
                child: Text(copy.confirm),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 12 个色相 × 2 个明度，够挑又不至于变成调色板地狱
  static List<Color> _palette() {
    const List<double> hues = <double>[
      8, 32, 52, 90, 130, 155, 185, 205, 230, 265, 295, 330,
    ];
    final List<Color> colors = <Color>[];
    for (final double hue in hues) {
      colors.add(HSLColor.fromAHSL(1, hue, 0.34, 0.52).toColor());
      colors.add(HSLColor.fromAHSL(1, hue, 0.24, 0.42).toColor());
    }
    return colors;
  }

  static String _toHex(Color color) {
    final int argb = color.toARGB32();
    final String rgb = (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
    return '#${rgb.toUpperCase()}';
  }

  static Color? _parseHex(String input) {
    final String value = input.trim().replaceFirst('#', '');
    if (value.length != 6) {
      return null;
    }
    final int? rgb = int.tryParse(value, radix: 16);
    if (rgb == null) {
      return null;
    }
    return Color(0xFF000000 | rgb);
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? palette.textPrimary : Colors.transparent,
            width: 2,
          ),
        ),
        child: selected
            ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
            : null,
      ),
    );
  }
}

/// 打开自定义颜色弹层
Future<void> showThemeColorSheet(
  BuildContext context, {
  required Color initialColor,
  required ValueChanged<Color> onSubmit,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext context) =>
        ThemeColorSheet(initialColor: initialColor, onSubmit: onSubmit),
  );
}
