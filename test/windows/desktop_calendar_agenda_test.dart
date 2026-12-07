import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/plans/presentation/widgets/desktop_calendar_agenda.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final date = DateTime(2026, 12, 3);
  PlanEntry plan(String title, int hour, [int offset = 0]) => PlanEntry(
    id: title,
    title: title,
    at: DateTime(2026, 12, 3 + offset, hour),
    createdAt: date,
  );

  Future<void> pump(
    WidgetTester tester, {
    List<PlanEntry> plans = const [],
    DateTime? selectedDay,
    double width = 1150,
    ValueChanged<PlanEntry>? onPlan,
    VoidCallback? onCreate,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              height: 480,
              child: DesktopAgendaBoard(
                plans: plans,
                today: date,
                onPlan: onPlan ?? (_) {},
                onCreate: onCreate ?? () {},
                selectedDay: selectedDay,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Agenda opens chronological rows and supports empty creation', (
    tester,
  ) async {
    var created = false;
    await pump(tester, width: 500, onCreate: () => created = true);
    await tester.tap(find.text('添加计划'));
    await tester.pumpAndSettle();
    expect(created, isTrue);
    PlanEntry? item;
    await pump(
      tester,
      width: 670,
      plans: [plan('晚些安排', 14), plan('明日安排', 10, 1), plan('早些安排', 9)],
      onPlan: (p) => item = p,
    );
    final first = tester.getCenter(find.text('早些安排')).dy;
    expect(first, lessThan(tester.getCenter(find.text('晚些安排')).dy));
    await tester.tap(find.text('明日安排'));
    expect(item?.title, '明日安排');
  });

  testWidgets(
    'Compact date panel shows only selected day and scrolls dense plans',
    (tester) async {
      await pump(
        tester,
        width: 220,
        selectedDay: date,
        plans: [
          for (var i = 0; i < 73; i++) plan('密集安排 $i', i % 24),
          plan('隔日计划', 10, 1),
        ],
      );
      expect(find.text('73 项计划'), findsOneWidget);
      expect(find.text('隔日计划'), findsNothing);
      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(0));
      expect(tester.takeException(), isNull);
    },
  );
}
