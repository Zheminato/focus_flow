import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/app/state/app_scope.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/app/theme/app_palette.dart';
import 'package:focus_flow/features/quadrants/presentation/quadrants_page.dart';
import 'package:focus_flow/features/quadrants/presentation/widgets/quadrant_card.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:focus_flow/shared/utils/date_labels.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const headline = 'A task long enough to wrap when the quadrant is narrow';
  final quadrant = Quadrant.urgentImportant;
  final at = DateTime(2026, 12, 3, 9, 15);

  Future<(Finder, AppState, String)> showPage(
    WidgetTester tester,
    Size size, {
    double scale = 1.25,
    TargetPlatform platform = TargetPlatform.windows,
  }) async {
    final state = AppState.demo();
    final copy = CopyController();
    addTearDown(state.dispose);
    addTearDown(copy.dispose);
    for (var i = 0; i < 15; i++) {
      state.addPlan(
        title: i == 0 ? headline : 'Task row $i',
        at: at.add(Duration(minutes: i)),
        quadrant: quadrant,
      );
    }
    for (final other in Quadrant.values.where((q) => q != quadrant)) {
      state.addPlan(
        title: other == Quadrant.unclassified
            ? 'Unclassified task'
            : 'Other quadrant',
        at: at,
        quadrant: other,
      );
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: CopyScope(
          controller: copy,
          child: MaterialApp(
            theme: ThemeData(platform: platform),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const Scaffold(body: QuadrantsPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final firstCard = find.byWidgetPredicate(
      (widget) => widget is QuadrantCard && widget.quadrant == quadrant,
    );
    return (firstCard, state, copy.copy.quadrantName(quadrant));
  }

  for (final size in const [Size(1445, 822), Size(640, 620), Size(450, 510)]) {
    testWidgets('Windows at $size keeps larger type and scrollable rows', (
      tester,
    ) async {
      final (card, state, heading) = await showPage(tester, size);
      final date = DateLabels.relativeTime(at, state.today);
      Text inCard(String text) => tester.widget<Text>(
        find.descendant(of: card, matching: find.text(text)),
      );
      expect(inCard(heading).style?.fontSize, 16.5);
      expect(inCard(headline).style?.fontSize, 14.5);
      expect(inCard(date).style?.fontSize, 12);
      final dateColor = inCard(date).style!.color!;
      expect(
        dateColor.computeLuminance(),
        lessThan(AppPalette.light.textSecondary.computeLuminance()),
      );
      final list = find.descendant(of: card, matching: find.byType(ListView));
      expect(list, findsOneWidget);
      final firstVisible = find.text(headline).hitTestable();
      expect(firstVisible, findsOneWidget);
      await tester.drag(list, const Offset(0, -100));
      await tester.pumpAndSettle();
      expect(
        tester
            .state<ScrollableState>(
              find.descendant(of: list, matching: find.byType(Scrollable)),
            )
            .position
            .pixels,
        greaterThan(0),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('filter remains available when group headings are hidden', (
    tester,
  ) async {
    await showPage(tester, const Size(1000, 700));
    expect(find.byType(QuadrantCard), findsNWidgets(4));
    await tester.tap(find.byKey(const ValueKey('quadrant-filter')));
    await tester.pumpAndSettle();
    final category = find.byKey(
      ValueKey('quadrant-filter-option-${Quadrant.importantNotUrgent.index}'),
    );
    expect(category, findsOneWidget);
    await tester.tap(category);
    await tester.pumpAndSettle();
    expect(find.byType(QuadrantCard), findsOneWidget);
    expect(find.text(headline), findsNothing);
    await tester.tap(find.byKey(const ValueKey('quadrant-grouped')));
    await tester.pumpAndSettle();
    expect(find.text('任务列表'), findsOneWidget);
    expect(find.text(headline), findsNothing);
    await tester.tap(find.byKey(const ValueKey('quadrant-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quadrant-filter-all')));
    await tester.pumpAndSettle();
    expect(find.byType(QuadrantCard), findsOneWidget);
    expect(find.text(headline), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('unclassified has a neutral filter without a fifth quadrant', (
    tester,
  ) async {
    await showPage(tester, const Size(1250, 720));
    expect(find.byType(QuadrantCard), findsNWidgets(4));
    expect(find.text('Unclassified task'), findsNothing);
    expect(
      AppPalette.light.quadrantColor(Quadrant.unclassified.paletteIndex),
      AppPalette.light.textSecondary,
    );
    await tester.tap(
      find.byKey(const ValueKey('quadrant-unclassified-summary')),
    );
    await tester.pumpAndSettle();
    final card = tester.widget<QuadrantCard>(find.byType(QuadrantCard));
    expect(card.quadrant, Quadrant.unclassified);
    expect(card.plans.single.title, 'Unclassified task');
    expect(find.text(headline), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Android keeps the original type scale', (tester) async {
    final (_, state, heading) = await showPage(
      tester,
      const Size(390, 740),
      scale: 1,
      platform: TargetPlatform.android,
    );
    expect(tester.widget<Text>(find.text(heading)).style?.fontSize, 12.8);
    expect(tester.widget<Text>(find.text(headline)).style?.fontSize, 11.3);
    final date = DateLabels.relativeTime(at, state.today);
    expect(tester.widget<Text>(find.text(date).first).style?.fontSize, 9.5);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
