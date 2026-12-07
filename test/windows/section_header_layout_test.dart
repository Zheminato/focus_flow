import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:focus_flow/shared/widgets/page_header.dart';

void main() {
  testWidgets('section actions stay visible in narrow scaled desktop cards', (
    tester,
  ) async {
    var activated = false;
    for (final width in [770.0, 219.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: SectionHeader(
                    title: 'Recent activity',
                    badge: const Text('02'),
                    trailingText: 'View all',
                    onTrailingTap: () => activated = true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: 'at ${width}px');
      final title = tester.getRect(find.text('Recent activity'));
      final action = tester.getRect(find.byType(TextButton));
      expect(title.overlaps(action), isFalse);
      expect(
        action.top,
        width == 770
            ? lessThan(title.bottom)
            : greaterThanOrEqualTo(title.bottom),
      );
    }
    await tester.tap(find.byType(TextButton));
    expect(activated, isTrue);
  });
}
