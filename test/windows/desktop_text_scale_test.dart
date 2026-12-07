import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/app/navigation/desktop_app_control.dart';
import 'package:focus_flow/app/navigation/main_shell.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/app/state/theme_controller.dart';

void main() {
  testWidgets(
    'Native UI has modestly larger type and remains usable when narrowed',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      await t.binding.setSurfaceSize(const Size(1445, 822));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final app = AppState.demo();
      final theme = ThemeController();
      final copy = CopyController();
      final control = DesktopAppControl(theme, copy);
      await t.pumpWidget(
        FocusFlowApp(
          appState: app,
          themeController: theme,
          copyController: copy,
          desktopControl: control,
        ),
      );
      await t.pumpAndSettle();
      final shell = t.element(find.byType(MainShell));
      expect(MediaQuery.textScalerOf(shell).scale(14), closeTo(14.98, .02));
      for (final size in [const Size(550, 630), const Size(1024, 640)]) {
        await t.binding.setSurfaceSize(size);
        await t.pumpAndSettle();
        for (final p in ['plans', 'quadrants', 'tasks', 'home']) {
          control.navigate!(p);
          await t.pumpAndSettle();
          expect(t.takeException(), isNull, reason: '$p at $size');
        }
      }
      await t.pumpWidget(const SizedBox.shrink());
      app.dispose();
      theme.dispose();
      copy.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
    skip: !Platform.isWindows,
  );
}
