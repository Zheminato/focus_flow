import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/theme/app_palette.dart';
import 'package:focus_flow/app/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const desktopRadius = BorderRadius.all(Radius.circular(6));

  test('R2 light surfaces match the design tokens', () {
    final theme = AppTheme.build(
      Brightness.light,
      AppTheme.seedColor,
      desktop: true,
    );
    final palette = theme.extension<AppPalette>()!;
    expect(theme.scaffoldBackgroundColor, const Color(0xFFF4F5F7));
    expect(palette.card, const Color(0xFFFFFFFF));
    expect(theme.colorScheme.onSurface, const Color(0xFF252A32));
    expect(theme.colorScheme.onSurfaceVariant, const Color(0xFF626B79));
    expect(theme.colorScheme.primary, const Color(0xFF426B9F));
    final field = theme.inputDecorationTheme;
    expect(
      (field.enabledBorder as OutlineInputBorder).borderRadius,
      desktopRadius,
    );
    expect(field.enabledBorder?.borderSide.color, palette.border);
    expect(field.focusedBorder?.borderSide.width, 2);
    expect(field.errorBorder?.borderSide.color, theme.colorScheme.error);
    expect(theme.bottomSheetTheme.showDragHandle, false);
  });

  test('desktop dark controls preserve readable and coherent surfaces', () {
    final theme = AppTheme.build(
      Brightness.dark,
      AppTheme.seedColor,
      desktop: true,
    );
    final palette = theme.extension<AppPalette>()!;
    expect(palette.background, const Color(0xFF20242B));
    expect(theme.dialogTheme.backgroundColor, palette.card);
    expect(theme.datePickerTheme.backgroundColor, palette.card);
    expect(theme.timePickerTheme.backgroundColor, palette.card);
    expect(theme.popupMenuTheme.color, palette.card);
    final contrast =
        (palette.textSecondary.computeLuminance() + 0.05) /
        (palette.card.computeLuminance() + 0.05);
    expect(contrast, greaterThan(4.5));
  });

  test('desktop appearance keeps independent accent choices', () {
    final theme = AppTheme.build(
      Brightness.light,
      const Color(0xFFAE7015),
      desktop: true,
    );
    expect(theme.colorScheme.primary, isNot(const Color(0xFF426B9F)));
    expect(theme.extension<AppPalette>()?.card, const Color(0xFFFFFFFF));
  });

  test('default mobile theme retains mobile controls', () {
    final theme = AppTheme.build(Brightness.light, AppTheme.seedColor);
    final border =
        theme.inputDecorationTheme.enabledBorder! as OutlineInputBorder;
    expect(border.borderRadius, BorderRadius.circular(AppDimens.smallRadius));
    expect(border.borderSide, BorderSide.none);
    expect(theme.bottomSheetTheme.showDragHandle, true);
  });
}
