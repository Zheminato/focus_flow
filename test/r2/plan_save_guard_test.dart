import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_editor_sheet.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('failed create keeps the input in the actual editor', (
    tester,
  ) async {
    final clock = DateTime(2026, 12, 3, 10);
    final copy = CopyController();
    addTearDown(copy.dispose);
    var attempts = 0;
    await tester.pumpWidget(
      CopyScope(
        controller: copy,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => PlanEditorSheet(
                    initialDay: clock,
                    initialAt: clock,
                    initialTitle: '复习控制系统',
                    onSubmit: (_) =>
                        fail('Legacy void save should not be used'),
                    tryCreate: (result) {
                      attempts++;
                      expect(result.title, '离线草稿');
                      return attempts == 2;
                    },
                  ),
                ),
                child: const Text('新建'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('新建'));
    await tester.pumpAndSettle();
    final title = find.byType(TextField).first;
    await tester.enterText(title, '离线草稿');
    final save = find
        .descendant(
          of: find.byType(PlanEditorSheet),
          matching: find.byType(FilledButton),
        )
        .last;
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(find.byKey(const ValueKey('plan-save-error')), findsOneWidget);
    expect(tester.widget<TextField>(title).controller!.text, '离线草稿');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.byType(PlanEditorSheet), findsNothing);
  });
}
