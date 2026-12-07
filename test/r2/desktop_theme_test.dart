import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/theme/app_palette.dart';
import 'package:focus_flow/app/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('R2 uses approved Win32 visual tokens in both themes', () {
    final light = AppTheme.build(
      Brightness.light,
      AppTheme.seedColor,
      desktop: true,
    );
    final dark = AppTheme.build(
      Brightness.dark,
      AppTheme.seedColor,
      desktop: true,
    );
    expect(light.scaffoldBackgroundColor, const Color(0xFFF4F5F7));
    expect(light.extension<AppPalette>()!.card, const Color(0xFFFFFFFF));
    expect(light.colorScheme.primary, const Color(0xFF426B9F));
    expect(dark.scaffoldBackgroundColor, const Color(0xFF20242B));
    expect(dark.colorScheme.primary, const Color(0xFFA0BCE4));
    expect(dark.extension<AppPalette>()!.border, const Color(0xFF3A414C));
  });

  test('preset changes accent but not neutral desktop surfaces', () {
    final preview = AppTheme.build(
      Brightness.light,
      const Color(0xFFC89A6B),
      desktop: true,
    );
    expect(preview.colorScheme.primary, isNot(const Color(0xFF426B9F)));
    expect(preview.scaffoldBackgroundColor, const Color(0xFFF4F5F7));
  });

  test(
    'Android/default surfaces and button sizes retain their existing theme',
    () {
      final inherited = AppTheme.build(Brightness.light, AppTheme.seedColor);
      expect(inherited.scaffoldBackgroundColor, isNot(const Color(0xFFF4F5F7)));
      expect(
        inherited.filledButtonTheme.style!.minimumSize!.resolve({})!.height,
        52,
      );
    },
  );
}
