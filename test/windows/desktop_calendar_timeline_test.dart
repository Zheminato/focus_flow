import 'dart:ui' show Canvas, Paint, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/plans/presentation/widgets/desktop_calendar_timeline.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final wednesday = DateTime(2026, 12, 2);

  Future<void> pump(
    WidgetTester tester, {
    bool week = false,
    Size viewport = const Size(1220, 720),
    double textScale = 1,
    int? days,
    List<PlanEntry> plans = const [],
    ValueChanged<DateTime>? onCreate,
    ValueChanged<PlanEntry>? onPlan,
    void Function(PlanEntry, DateTime)? onReschedule,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = viewport;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: DesktopHourBoard(
            date: wednesday,
            today: wednesday,
            week: week,
            days: days,
            plans: plans,
            onDate: (_) {},
            onPlan: onPlan ?? (_) {},
            onCreate: onCreate ?? (_) {},
            onReschedule: onReschedule,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder slots(DateTime day) =>
      find.byKey(ValueKey('calendar-slots-${day.toIso8601String()}'));

  Future<void> dateLayout(WidgetTester tester, {int? days}) async {
    await pump(tester, days: days, week: days == null);
    expect(find.text(days == null ? '11/30' : '12/2'), findsOneWidget);
    expect(find.text(days == null ? '12/6' : '12/4'), findsOneWidget);
    if (days != null) expect(find.text('11/30'), findsNothing);
  }

  testWidgets('Week starts Monday and Three Days starts on selection', (
    tester,
  ) async {
    await dateLayout(tester);
    await dateLayout(tester, days: 3);
  });

  for (final span in [1, 3, 7]) {
    testWidgets('$span-day calendar labels and draws only two-hour slots', (
      tester,
    ) async {
      await pump(tester, days: span, week: span == 7);
      for (var hour = 0; hour < 24; hour++) {
        final hourLabel = hour.toString().padLeft(2, '0');
        expect(
          find.text('$hourLabel:00'),
          hour.isEven ? findsOneWidget : findsNothing,
        );
        expect(find.text('$hourLabel:30'), findsNothing);
      }
      expect(find.text('24:00'), findsNothing);

      final slotPaint = find.descendant(
        of: slots(wednesday),
        matching: find.byType(CustomPaint),
      );
      final painter = tester.widget<CustomPaint>(slotPaint).painter!;
      final size = tester.getSize(slotPaint);
      final canvas = _LineCanvas();
      painter.paint(canvas, size);
      final horizontal = canvas.lines.where((line) => line.$1.dy == line.$2.dy);
      expect(horizontal, hasLength(13));
      for (final (index, (start, end)) in horizontal.indexed) {
        final y = size.height * index / 12;
        expect(start.dx, 0);
        expect(end.dx, size.width);
        expect(start.dy, closeTo(y, 0.001));
      }
    });
  }

  testWidgets(
    'A click creates at its quarter-hour, a drag changes date and time',
    (tester) async {
      final at = DateTime(2026, 12, 2, 9, 15);
      final plan = PlanEntry(
        id: 'demo',
        title: 'synthetic task',
        at: at,
        createdAt: at,
      );
      DateTime? created;
      DateTime? moved;
      PlanEntry? dragged;
      await pump(
        tester,
        days: 3,
        plans: [plan],
        onCreate: (at) => created = at,
        onReschedule: (plan, at) {
          dragged = plan;
          moved = at;
        },
      );
      final thursday = DateTime(2026, 12, 3);
      final origin = tester.getTopLeft(slots(thursday));
      final target =
          origin +
          Offset(
            55,
            (10 * 4 + 1.3) * tester.getSize(slots(thursday)).height / 96,
          );
      await tester.tapAt(target);
      await tester.pumpAndSettle();
      expect(created, DateTime(2026, 12, 3, 10, 15));
      expect(find.text('09:15'), findsOneWidget);
      final card = find.byWidgetPredicate(
        (widget) =>
            widget is Draggable<PlanEntry> && widget.data?.id == plan.id,
      );
      final dayTop = tester.getTopLeft(slots(wednesday)).dy;
      final hourHeight = tester.getSize(slots(wednesday)).height / 24;
      expect(
        tester.getTopLeft(card).dy - dayTop,
        closeTo(8 * hourHeight + 4, 0.001),
      );
      final point = tester.getCenter(find.textContaining('synthetic task'));
      final gesture = await tester.startGesture(point);
      await gesture.moveBy(const Offset(25, 3));
      await tester.pump();
      await gesture.moveTo(target);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(dragged?.id, plan.id);
      expect(moved, DateTime(2026, 12, 3, 10, 15));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Narrow horizontal Week keeps today header within its column', (
    tester,
  ) async {
    await pump(
      tester,
      week: true,
      viewport: const Size(680, 600),
      textScale: 1.25,
    );
    expect(find.text('12/2'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Calendar span changes the scale; empty Week offers one-click creation',
    (tester) async {
      DateTime? result;
      await pump(
        tester,
        week: true,
        viewport: const Size(860, 660),
        onCreate: (at) => result = at,
      );
      final weekHeight = tester.getSize(slots(wednesday)).height;
      await tester.tap(find.text('添加计划'));
      await tester.pumpAndSettle();
      expect(result, DateTime(2026, 12, 2, 9));
      await pump(tester, viewport: const Size(860, 660));
      expect(tester.getSize(slots(wednesday)).height, greaterThan(weekHeight));
      expect(tester.takeException(), isNull);
    },
  );

  for (final span in [3, 7]) {
    testWidgets(
      '$span-day view stacks two-hour cells in time order without crossing boundaries',
      (tester) async {
        final thursday = DateTime(2026, 12, 3);
        PlanEntry plan(String id, int hour, int minute) => PlanEntry(
          id: id,
          title: 'task ' + id,
          at: DateTime(2026, 12, 3, hour, minute),
          createdAt: thursday,
        );
        final entries = [
          plan('late', 23, 59),
          plan('e', 12, 0),
          plan('d', 11, 59),
          plan('c', 10, 15),
          plan('b', 10, 0),
          plan('a', 10, 0),
          plan('previous', 9, 59),
          plan('midnight', 0, 0),
        ];
        PlanEntry? opened;
        await pump(
          tester,
          viewport: const Size(1670, 920),
          textScale: 1.07,
          week: span == 7,
          days: span == 3 ? 3 : null,
          plans: entries,
          onPlan: (plan) => opened = plan,
        );
        Finder marker(String id) => find.byKey(ValueKey('timeline-mark-' + id));
        final day = tester.getRect(slots(thursday));
        final band = day.height / 12;
        for (final entry in entries) {
          final cell = (entry.at.hour ~/ 2);
          final box = tester.getRect(marker(entry.id));
          expect(box.top, greaterThan(day.top + cell * band));
          expect(box.bottom, lessThan(day.top + (cell + 1) * band));
          expect(box.left, closeTo(day.left + 4, 0.001));
          expect(box.right, closeTo(day.right - 4, 0.001));
        }
        final a = tester.getRect(marker('a'));
        final b = tester.getRect(marker('b'));
        final c = tester.getRect(marker('c'));
        expect(b.top, greaterThan(a.bottom));
        expect(c.top, greaterThan(b.bottom));
        expect(find.text('10:15'), findsOneWidget);
        await tester.ensureVisible(marker('c'));
        await tester.pumpAndSettle();
        await tester.tap(marker('c'));
        expect(opened?.id, 'c');
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('Crowded hour fits the column and opens every event on demand', (
    tester,
  ) async {
    final plans = [
      for (var i = 0; i < 4; i++)
        PlanEntry(
          id: 'id$i',
          title: '合成安排 $i',
          at: DateTime(2026, 12, 2, 9, 15, i),
          createdAt: wednesday,
        ),
    ];
    PlanEntry? opened;
    await pump(
      tester,
      viewport: const Size(680, 600),
      textScale: 1.25,
      week: true,
      plans: plans,
      onPlan: (plan) => opened = plan,
    );
    await tester.tap(find.text('+3'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('合成安排 3'));
    await tester.pumpAndSettle();
    expect(opened?.id, 'id3');
    expect(tester.takeException(), isNull);
  });
}

class _LineCanvas implements Canvas {
  final lines = <(Offset, Offset)>[];

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) => lines.add((p1, p2));

  @override
  void drawRect(Rect rect, Paint paint) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
