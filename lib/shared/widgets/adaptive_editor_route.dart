import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_theme.dart';

/// Reuses the same form and controller on mobile and Windows. On desktop
/// the route owns margins, focus traversal, and dismissal; the editor
/// owns validation, scrolling, and deciding when to pop an accepted result.
Future<T?> showAdaptiveEditor<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = false,
  double maxWidth = 640,
}) {
  if (Theme.of(context).platform != TargetPlatform.windows) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
    );
  }

  return showDialog<T>(
    context: context,
    // Keep the same navigator and result semantics as the original sheet.
    useRootNavigator: false,
    builder: (context) => Dialog(
      alignment: Alignment.center,
      insetPadding: const EdgeInsets.all(R2DesktopMetrics.pagePadding),
      child: SizedBox(
        key: const ValueKey('r2-desktop-editor-frame'),
        width: maxWidth,
        child: Builder(builder: builder),
      ),
    ),
  );
}
