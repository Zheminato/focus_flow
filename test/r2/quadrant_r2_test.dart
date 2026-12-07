import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/app/state/app_scope.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_editor_sheet.dart';
import 'package:focus_flow/features/quadrants/presentation/quadrants_page.dart';
import 'package:focus_flow/features/quadrants/presentation/widgets/quadrant_card.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const headline = '这个非常长的任务名称也应该有完整两行宽度，而不是被空白时间列压缩到几个字';
  const quadrant = Quadrant.urgentImportant;

  Future<(AppState, Finder, String)> render(
    WidgetTester tester,
    Size size, {
    bool dark = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime(2026, 12, 3);
    final state = AppState.demo(now: now);
    final copy = CopyController();
    addTearDown(state.dispose);
    addTearDown(copy.dispose);
    final entry = state.createPlan(
      title: headline,
      at: DateTime(2026, 12, 3, 8, 45),
      quadrant: quadrant,
    )!;
    for (var i = 0; i < 18; i++) {
      state.addPlan(
        title: '任务 $i',
        at: DateTime(2026, 12, 3, 10, i),
        quadrant: quadrant,
      );
    }
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: CopyScope(
          controller: copy,
          child: MaterialApp(
            theme: ThemeData(
              platform: TargetPlatform.windows,
              brightness: dark ? Brightness.dark : Brightness.light,
            ),
            home: const Scaffold(body: QuadrantsPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final card = find.byWidgetPredicate(
      (w) => w is QuadrantCard && w.quadrant == quadrant,
    );
    return (state, card, entry.id);
  }

  for (final size in [const Size(1280, 720), const Size(860, 620)]) {
    testWidgets(
      'desktop long title uses row width; header remains fixed at $size',
      (tester) async {
        final (_, card, id) = await render(
          tester,
          size,
          dark: size.width == 860,
        );
        final title = find.text(headline);
        final row = find.byKey(ValueKey('quadrant-row-$id'));
        final list = find.descendant(of: card, matching: find.byType(ListView));
        final heading = find
            .descendant(of: card, matching: find.byType(Row))
            .first;
        final headingTop = tester.getTopLeft(heading);
        final titleWidget = tester.widget<Text>(title);
        expect(titleWidget.maxLines, 2);
        expect(
          tester.getSize(row).width - tester.getSize(title).width,
          lessThan(50),
        );
        await tester.drag(list, const Offset(0, -125));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(heading), headingTop);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('status and details are independently actionable', (
    tester,
  ) async {
    final (state, _, id) = await render(tester, const Size(1280, 720));
    await tester.tap(find.byKey(ValueKey('quadrant-status-$id')));
    await tester.pumpAndSettle();
    expect(state.planById(id)!.isDone, isTrue);
    final title = find.text(headline);
    Focus.of(tester.element(title)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(PlanEditorSheet), findsOneWidget);
    expect(state.planById(id)!.isDone, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
