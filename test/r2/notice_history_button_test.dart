import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/features/date_events/r2/date_event_repository.dart';
import 'package:focus_flow/features/reminders/r2/notice_history_button.dart';
import 'package:focus_flow/features/reminders/r2/notice_ledger.dart';
import 'package:focus_flow/features/reminders/r2/notice_projection.dart';
import 'package:focus_flow/features/reminders/r2/reminder_runner.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'bell navigates to a recorded target, filters unread and persists mark all',
    (tester) async {
      final due = DateTime(2026, 12, 9, 10);
      final setup = (await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('r2-notice-bell-');
        final db = await FocusFlowDatabase.open(path: dir.path + '/fixture.db');
        final ledger = R2NoticeLedger(db.db);
        await ledger.ensure();
        final state = AppState.demo(now: due);
        final runner = R2ReminderRunner(
          state,
          R2DateEventRepository(db.db),
          ledger,
          clock: () => due,
        );
        Future<R2Notice> add(String id, R2NoticeKind kind) async {
          final notice = R2Notice(
            kind: kind,
            targetId: id,
            occurrence: id,
            due: due,
            title: id,
          );
          await ledger.dispatch(notice, now: due, handoff: (_) async => true);
          return notice;
        }

        final read = await add('Already read', R2NoticeKind.plan);
        await ledger.markHistoryRead(read.key, now: due);
        await add('Upcoming review', R2NoticeKind.plan);
        await add('Release date', R2NoticeKind.dateEvent);
        return (dir: dir, db: db, ledger: ledger, runner: runner, state: state);
      }))!;
      Future<void> settleRead() async {
        await tester.pump();
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await tester.pumpAndSettle();
      }

      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await settleRead();
      }

      R2NoticeDestination? selected;
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topRight,
                child: R2NoticeHistoryButton(
                  runner: setup.runner,
                  onOpen: (destination) async {
                    selected = destination;
                  },
                ),
              ),
            ),
          ),
        );
        await settleRead();
        final bell = find.byKey(const ValueKey('r2-notice-history'));
        await tap(bell);
        expect(find.text('Already read'), findsOneWidget);
        final unread = find.text('\u672a\u8bfb (2)');
        expect(unread, findsOneWidget);
        await tap(unread);
        expect(find.text('Already read'), findsNothing);
        expect(find.text('Upcoming review'), findsOneWidget);
        await tap(find.text('Release date'));
        expect(
          (selected?.id, selected?.kind),
          ('Release date', R2NoticeKind.dateEvent),
        );
        await tap(bell);
        expect(find.text('Already read'), findsOneWidget);
        final readAll = find.text('\u5168\u90e8\u6807\u4e3a\u5df2\u8bfb');
        expect(readAll, findsOneWidget);
        await tap(readAll);
        final rows = (await tester.runAsync(setup.ledger.recentHistory))!;
        expect(rows.every((entry) => entry.isRead), isTrue);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() async {
          setup.state.dispose();
          await setup.db.close();
          await setup.dir.delete(recursive: true);
        });
      }
    },
    skip: !Platform.isWindows,
  );
}
