import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:focus_flow/app/copy/copy_provider.dart';
import 'package:focus_flow/app/state/app_scope.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/plans/presentation/widgets/desktop_plan_calendar.dart';

void main() {
  for (final (width, scale) in [
    (1280.0, 1.0),
    (804.0, 1.0),
    (1035.0, 1.3),
    (680.0, 1.3),
    (440.0, 1.0),
  ]) {
    testWidgets(
      'desktop calendar switches all views at width $width and text scale $scale',
      (t) async {
        await t.binding.setSurfaceSize(Size(width, 710));
        addTearDown(() => t.binding.setSurfaceSize(null));
        final copy = CopyController();
        final state = AppState.demo(now: DateTime(2026, 12, 3));
        final tapped = <DateTime>[];
        await t.pumpWidget(
          AppScope(
            state: state,
            child: CopyScope(
              controller: copy,
              child: MaterialApp(
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: Scaffold(
                  body: DesktopPlanCalendar(
                    onCreate: tapped.add,
                    onSlotCreate: tapped.add,
                    onEdit: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: 'initial week layout');
        final chip = find.byType(ChoiceChip);
        expect(chip, findsNWidgets(7));
        expect(find.text('日'), findsNothing);
        expect(find.text('日程'), findsOneWidget);
        if ((width - 44) >= 760 * scale) {
          // A desktop-width toolbar puts navigation, view choice and creation on one row.
          final viewCenter = t.getCenter(chip.first);
          final addCenter = t.getCenter(
            find.byKey(const ValueKey('desktop-calendar-add')),
          );
          expect(viewCenter.dy, closeTo(addCenter.dy, 1));
        }
        final initialRects = [
          for (var i = 0; i < DesktopCalendarView.values.length; i++)
            t.getRect(chip.at(i)),
        ];
        for (var i = 0; i < DesktopCalendarView.values.length; i++) {
          await t.tap(chip.at(i));
          await t.pumpAndSettle();
          expect(t.widget<ChoiceChip>(chip.at(i)).selected, isTrue);
          expect(
            [
              for (var j = 0; j < DesktopCalendarView.values.length; j++)
                t.getRect(chip.at(j)),
            ],
            initialRects,
            reason:
                'Every view shortcut must stay at its initial screen position.',
          );
          expect(
            t.takeException(),
            isNull,
            reason: 'view index $i at width $width and text scale $scale',
          );
        }
        await t.tap(find.byKey(const ValueKey('desktop-calendar-add')));
        expect(tapped, [DateTime(2026, 12, 3)]);
        await t.pumpWidget(const SizedBox.shrink());
        state.dispose();
        copy.dispose();
      },
    );
  }
}
