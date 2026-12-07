import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/r2/data_baseline.dart';
import 'package:focus_flow/features/date_events/r2/date_event.dart';
import 'package:focus_flow/features/date_events/r2/date_event_repository.dart';
import 'package:focus_flow/features/date_events/r2/date_events_page.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'real date page persists create, edit, pin, filtering, order and archive/restore',
    (tester) async {
      final target = ValueNotifier<({String id, int request})?>(null);
      addTearDown(target.dispose);
      late final Directory directory;
      late final FocusFlowDatabase database;
      late final R2DateEventRepository repository;
      await tester.runAsync(() async {
        directory = await Directory.systemTemp.createTemp('r2-date-page-');
        database = await FocusFlowDatabase.open(
          path: '${directory.path}/fixture.db',
        );
        await migrateR2Baseline(database.db);
        repository = R2DateEventRepository(database.db, syncV2: true);
        for (var i = 1; i <= 2; i++) {
          await repository.create(
            R2DateEvent(
              id: 'fixed-$i',
              title: '已知倒数 $i',
              originalDay: R2CivilDate(2026, 12, 6),
              kind: R2DateEventKind.countdown,
              position: i,
            ),
          );
        }
      });
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });

      Future<void> until(Finder finder) async {
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          if (finder.evaluate().isNotEmpty) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        expect(finder, findsWidgets);
      }

      Finder key(String value) => find.byKey(ValueKey(value));
      Future<void> menu(String name, String action) async {
        await tester.tap(key(name));
        await tester.pumpAndSettle();
        await tester.tap(
          find.ancestor(
            of: find.text(action).last,
            matching: find.byWidgetPredicate(
              (widget) => widget is PopupMenuItem,
            ),
          ),
        );
        await tester.pump();
      }

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: R2DateEventsPage(
                repository: repository,
                clock: () => DateTime(2026, 12, 3, 10),
                targetRequests: target,
              ),
            ),
          ),
        );
      });
      await until(find.text('已知倒数 2'));
      await menu('r2-date-menu', '显示分类');
      final emptyCategory = find.widgetWithText(ChoiceChip, '纪念');
      await tester.tap(emptyCategory);
      await tester.pumpAndSettle();
      expect(find.text('此分类暂无项目'), findsOneWidget);
      await tester.tap(find.text('查看全部分类'));
      await tester.pumpAndSettle();
      expect(find.text('已知倒数 2'), findsOneWidget);
      await menu('r2-date-menu', '显示分类');
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(key('r2-date-card-fixed-1')).dx,
        lessThan(tester.getTopLeft(key('r2-date-card-fixed-2')).dx),
      );
      await tester.runAsync(() => menu('r2-date-actions-fixed-2', '向前移动'));
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
        if (tester.getTopLeft(key('r2-date-card-fixed-2')).dx <
            tester.getTopLeft(key('r2-date-card-fixed-1')).dx)
          break;
      }
      expect(
        tester.getTopLeft(key('r2-date-card-fixed-2')).dx,
        lessThan(tester.getTopLeft(key('r2-date-card-fixed-1')).dx),
      );

      await menu('r2-date-add', '生日');
      await tester.pumpAndSettle();
      final annual = key('r2-date-annual');
      expect(tester.widget<SwitchListTile>(annual).value, isTrue);
      bool saveEnabled() =>
          tester.widget<FilledButton>(key('r2-date-save')).onPressed != null;
      expect(saveEnabled(), isFalse, reason: 'name is required');
      await tester.enterText(key('r2-date-title'), '测试生日');
      await tester.pump();
      expect(saveEnabled(), isTrue);
      await tester.enterText(key('r2-date-day'), '2027-02-29');
      await tester.pump();
      expect(
        saveEnabled(),
        isFalse,
        reason: 'invalid dates are visible and blocked',
      );
      expect(find.text('请输入有效日期，例如 2026-12-03'), findsOneWidget);
      await tester.enterText(key('r2-date-day'), '2000-12-02');
      await tester.tap(key('r2-date-calendar'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(find.text('3').last);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextFormField>(key('r2-date-day')).controller?.text,
        '2000-12-03',
      );
      final green = find.byTooltip('绿色');
      await tester.ensureVisible(green);
      await tester.tap(green);
      await tester.pumpAndSettle();
      await tester.enterText(key('r2-date-note'), '只用测试备注');
      final reminder = find.widgetWithText(SwitchListTile, '到期提醒');
      await tester.ensureVisible(reminder);
      await tester.tap(reminder);
      await tester.pumpAndSettle();
      final lead = key('date-event-reminder-lead-days');
      await tester.ensureVisible(lead);
      await tester.enterText(lead, '367');
      await tester.pump();
      expect(
        saveEnabled(),
        isFalse,
        reason: 'invalid lead is not silently clamped',
      );
      expect(find.text('请输入 0–366 的整数。'), findsOneWidget);
      await tester.enterText(lead, '3');
      await tester.pump();
      await tester.ensureVisible(reminder);
      await tester.tap(reminder);
      await tester.pumpAndSettle();
      await tester.tap(reminder);
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(lead).controller?.text, '3');
      expect(saveEnabled(), isTrue);
      await tester.ensureVisible(key('r2-date-save'));
      await tester.runAsync(() async {
        await tester.tap(key('r2-date-save'));
        await tester.pump();
      });
      await until(find.text('今天'));
      expect(find.text('今天'), findsOneWidget);
      final created = (await tester.runAsync(
        () => repository.list(kind: R2DateEventKind.birthday),
      ))!.single;
      expect(created.reminderLeadDays, 3);
      expect(created.reminderMinutesOfDay, 540);
      final card = 'r2-date-card-${created.id}';
      await tester.tap(
        find.descendant(of: key(card), matching: find.text('测试生日')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(key('r2-date-title'), '改名后的生日');
      await tester.runAsync(() async {
        await tester.tap(key('r2-date-save'));
        await tester.pump();
      });
      await until(
        find.descendant(of: key(card), matching: find.text('改名后的生日')),
      );
      await tester.runAsync(() => menu('r2-date-actions-${created.id}', '置顶'));
      await until(find.byIcon(Icons.push_pin_outlined));

      await menu('r2-date-menu', '显示分类');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, '倒数'));
      await tester.pumpAndSettle();
      expect(find.text('改名后的生日'), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, '全部'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => menu('r2-date-actions-${created.id}', '归档'));
      for (var i = 0; i < 30 && key(card).evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(key(card), findsNothing);
      await menu('r2-date-menu', '查看归档');
      await until(key(card));
      await tester.runAsync(() => menu('r2-date-actions-${created.id}', '恢复'));
      await until(find.text('暂无归档'));
      final restored = await tester.runAsync(() => repository.get(created.id));
      expect(restored?.archived, isFalse);
      expect(restored?.pinned, isTrue);
      expect(restored?.reminderLeadDays, 3);
      expect(restored?.note, '只用测试备注');
      target.value = (id: created.id, request: 1);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextFormField>(key('r2-date-title')).controller?.text,
        '改名后的生日',
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      final actions = 'r2-date-actions-${created.id}';
      final confirm = key('r2-date-delete-confirm');
      await menu(actions, '删除');
      await tester.pumpAndSettle();
      expect(confirm, findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(
        (await tester.runAsync(() => repository.get(created.id)))?.id,
        created.id,
      );
      await menu(actions, '删除');
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(confirm);
        await tester.pump();
      });
      for (var i = 0; i < 60 && key(card).evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(key(card), findsNothing);
      await tester.runAsync(() async {
        expect(await repository.get(created.id), isNull);
        expect(await repository.get('fixed-1'), isNotNull);
        final entity = await database.db.query(
          'sync_entities',
          where: 'entity = ? AND id = ?',
          whereArgs: ['dateEvents', created.id],
        );
        expect(entity.single['deleted'], 1);
        final reminders = await database.db.query(
          'r2_reminder_rules',
          where: 'date_event_id = ?',
          whereArgs: [created.id],
        );
        expect(reminders, isEmpty);
      });
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !Platform.isWindows,
  );
}
