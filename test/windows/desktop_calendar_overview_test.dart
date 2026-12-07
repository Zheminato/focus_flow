import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/plans/presentation/widgets/desktop_calendar_overview.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:material_ui/material_ui.dart';

PlanEntry item(String title, int day, int hour) => PlanEntry(
  id: title,
  title: title,
  at: DateTime(2026, 12, day, hour, 15),
  createdAt: DateTime(2026, 12),
);

Widget app(Widget view) => MaterialApp(
  home: Scaffold(body: SizedBox(width: 780, height: 400, child: view)),
);

void main() {
  testWidgets(
    'month shows previews, opens date and plan, and preserves drag time',
    (tester) async {
      DateTime? date;
      PlanEntry? plan;
      DateTime? moved;
      final plans = [
        item('晚自习', 2, 20),
        item('晚间复盘', 2, 21),
        item('准备面试', 2, 9),
        item('做报告', 2, 15),
      ];
      await tester.pumpWidget(
        app(
          DesktopMonthBoard(
            date: DateTime(2026, 12, 2),
            today: DateTime(2026, 12, 3),
            plans: plans,
            onDate: (d) => date = d,
            onPlan: (p) => plan = p,
            onReschedule: (p, d) {
              plan = p;
              moved = d;
            },
          ),
        ),
      );
      expect(find.text('准备面试'), findsOneWidget);
      expect(find.text('做报告'), findsOneWidget);
      expect(find.text('晚自习'), findsNothing);
      expect(find.text('+2'), findsOneWidget);
      await tester.tap(find.text('+2'));
      expect(date, DateTime(2026, 12, 2));
      await tester.tap(find.text('准备面试'));
      expect(plan?.title, '准备面试');
      final target = find.byKey(const ValueKey('month-2026-12-0-3'));
      final pointer = await tester.startGesture(
        tester.getCenter(find.text('做报告')),
      );
      await pointer.moveBy(const Offset(12, 0));
      await tester.pump();
      await pointer.moveTo(tester.getCenter(target));
      await tester.pump();
      await pointer.up();
      await tester.pump();
      expect(plan?.title, '做报告');
      expect(moved, DateTime(2026, 12, 3, 15, 15));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'year presents density and handles date selection on a scrollable panel',
    (tester) async {
      DateTime? selected;
      await tester.pumpWidget(
        app(
          DesktopYearBoard(
            date: DateTime(2026, 1, 2),
            today: DateTime(2026, 12, 3),
            plans: [
              PlanEntry(
                id: 'a',
                title: '测试日程',
                at: DateTime(2026, 1, 3, 10),
                createdAt: DateTime(2026, 1),
              ),
            ],
            onDate: (date) => selected = date,
            onPlan: (_) {},
          ),
        ),
      );
      expect(find.byTooltip('1 月 3 日 · 1 项'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('year-2026-1-3')));
      expect(selected, DateTime(2026, 1, 3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'two week view starts on the selected Monday across a month boundary',
    (tester) async {
      await tester.pumpWidget(
        app(
          DesktopMonthBoard(
            date: DateTime(2026, 12, 29),
            today: DateTime(2026, 12, 29),
            weeks: 2,
            plans: [
              PlanEntry(
                id: 'first',
                title: '第一周周一',
                at: DateTime(2026, 12, 28, 10),
                createdAt: DateTime(2026, 12),
              ),
              PlanEntry(
                id: 'last',
                title: '第二周周日',
                at: DateTime(2027, 1, 10, 17),
                createdAt: DateTime(2026, 12),
              ),
              PlanEntry(
                id: 'off',
                title: '第三周不显示',
                at: DateTime(2027, 1, 11, 10),
                createdAt: DateTime(2026, 12),
              ),
            ],
            onDate: (_) {},
            onPlan: (_) {},
          ),
        ),
      );
      expect(find.text('第一周周一'), findsOneWidget);
      expect(find.text('第二周周日'), findsOneWidget);
      expect(find.text('第三周不显示'), findsNothing);
    },
  );

  testWidgets('month adapts title density from a narrow to a tall viewport', (
    tester,
  ) async {
    final history = List.generate(10, (i) => item('plan-$i', 2, 8 + i));
    Future<void> draw(Size size) async {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DesktopMonthBoard(
              date: DateTime(2026, 12, 2),
              today: DateTime(2026, 12, 3),
              plans: history,
              onDate: (_) {},
              onPlan: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    }

    addTearDown(() => tester.binding.setSurfaceSize(null));
    await draw(const Size(355, 360));
    expect(find.text('plan-0'), findsOneWidget);
    expect(find.text('plan-2'), findsNothing);
    expect(
      find.byKey(const ValueKey('month-2026-12-0-6')).hitTestable(),
      findsOneWidget,
    );

    await draw(const Size(1260, 970));
    expect(find.text('plan-5'), findsOneWidget);
    expect(find.text('plan-9'), findsNothing);
    expect(find.text('+3'), findsOneWidget);
  });

  testWidgets(
    'empty month has a working quick-create and year layout uses available width',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(1080, 690));
      final selected = DateTime(2026, 12, 2);
      DateTime? create;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DesktopMonthBoard(
              date: selected,
              today: selected,
              plans: const [],
              onDate: (_) {},
              onPlan: (_) {},
              onCreate: (value) => create = value,
            ),
          ),
        ),
      );
      final quickCreate = find.byKey(
        const ValueKey('calendar-month-quick-add'),
      );
      expect(quickCreate, findsOneWidget);
      await tester.tap(quickCreate);
      expect(create, selected);
      expect(tester.takeException(), isNull);

      final year = DesktopYearBoard(
        date: selected,
        today: selected,
        plans: const [],
        onDate: (_) {},
        onPlan: (_) {},
      );
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: year)));
      await tester.pump();
      expect(find.text('全年暂无计划'), findsOneWidget);
      final jan = find.byKey(const ValueKey('year-month-2026-1'));
      final feb = find.byKey(const ValueKey('year-month-2026-2'));
      expect(tester.getTopLeft(feb).dy, tester.getTopLeft(jan).dy);
      expect(tester.getTopLeft(feb).dx, greaterThan(tester.getTopLeft(jan).dx));

      await tester.binding.setSurfaceSize(const Size(355, 480));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(feb).dy, greaterThan(tester.getTopLeft(jan).dy));
      expect(tester.takeException(), isNull);
    },
  );
}
