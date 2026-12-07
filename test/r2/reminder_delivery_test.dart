import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/features/date_events/r2/date_event.dart';
import 'package:focus_flow/features/reminders/r2/notice_ledger.dart';
import 'package:focus_flow/features/reminders/r2/notice_projection.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';

void main() {
  final due = DateTime(2026, 12, 3, 8, 45);
  final plan = PlanEntry(
    id: 'p',
    title: 'Title',
    at: DateTime(2026, 12, 3, 9),
    createdAt: due,
    reminderMinutes: 15,
  );
  R2Notice? eventFor(PlanEntry entry) =>
      r2PlanNotice(entry, start: due, end: due.add(const Duration(minutes: 1)));
  test('plan delivery keys distinguish moves but cancel completed rows immediately', () {
    final notice = eventFor(plan)!;
    expect(notice.due, due);
    expect(eventFor(plan.copyWith(status: PlanStatus.completed)), isNull);
    expect(eventFor(plan.copyWith(status: PlanStatus.abandoned)), isNull);
    expect(
      eventFor(plan.copyWith(at: plan.at.add(const Duration(hours: 1)))),
      isNull,
    );
    final moved = r2PlanNotice(
      plan.copyWith(at: plan.at.add(const Duration(hours: 1))),
      start: due,
      end: due.add(const Duration(hours: 2)),
    )!;
    expect(moved.key, isNot(notice.key));
  });
  test(
    'annual event observes February 29 on February 28 in a non-leap year',
    () {
      final event = R2DateEvent(
        id: 'annual',
        title: 'Birthday',
        originalDay: R2CivilDate(2024, 2, 29),
        kind: R2DateEventKind.birthday,
        annual: true,
        reminderMinutesOfDay: 540,
      );
      final start = DateTime(2027, 2, 28);
      expect(
        r2DateEventNotice(
          event,
          start: start,
          end: start.add(const Duration(days: 1)),
        )?.due,
        DateTime(2027, 2, 28, 9),
      );
      expect(
        r2DateEventNotice(
          event.withPlacement(archived: true),
          start: start,
          end: start.add(const Duration(days: 1)),
        ),
        isNull,
      );
    },
  );
  test('date-event advance uses civil calendar dates across years and leap fallback', () {
    final leap = R2DateEvent(
      id: 'leap-advance',
      title: 'Birthday',
      originalDay: R2CivilDate(2024, 2, 29),
      kind: R2DateEventKind.birthday,
      annual: true,
      reminderMinutesOfDay: 8 * 60 + 15,
      reminderLeadDays: 2,
    );
    final start = DateTime(2027, 2, 26, 8);
    final leapNotice = r2DateEventNotice(
      leap,
      start: start,
      end: DateTime(2027, 2, 26, 9),
    )!;
    expect(leapNotice.due, DateTime(2027, 2, 26, 8, 15));
    expect(leapNotice.occurrence, '2027-02-28');
    expect(
      r2DateEventNotice(
        leap.withPlacement(archived: true),
        start: start,
        end: DateTime(2027, 2, 26, 9),
      ),
      isNull,
    );
    final january = R2DateEvent(
      id: 'new-year',
      title: 'New year',
      originalDay: R2CivilDate(2027, 1, 1),
      kind: R2DateEventKind.anniversary,
      annual: true,
      reminderMinutesOfDay: 9 * 60,
      reminderLeadDays: 2,
    );
    final yearNotice = r2DateEventNotice(
      january,
      start: DateTime(2026, 12, 30),
      end: DateTime(2026, 12, 31),
    )!;
    expect(yearNotice.due, DateTime(2026, 12, 30, 9));
    expect(yearNotice.occurrence, '2027-01-01');
  });

  test(
    'ledger survives restart and retries only a known OS rejection',
    () async {
      final root = await Directory.systemTemp.createTemp('r2-notice-ledger-');
      final db = await FocusFlowDatabase.open(path: '${root.path}/fixture.db');
      addTearDown(() async {
        await db.close();
        await root.delete(recursive: true);
      });
      final ledger = R2NoticeLedger(db.db);
      await ledger.ensure();
      final notice = eventFor(plan)!;
      var attempts = 0;
      expect(
        await ledger.dispatch(
          notice,
          now: due,
          handoff: (_) async {
            attempts++;
            return false;
          },
        ),
        isFalse,
      );
      final duplicate = await Future.wait([
        for (var i = 0; i < 4; i++)
          ledger.dispatch(
            notice,
            now: due,
            handoff: (_) async {
              attempts++;
              return true;
            },
          ),
      ]);
      expect(duplicate.where((ok) => ok).length, 1);
      final reopened = R2NoticeLedger(db.db);
      await reopened.ensure();
      expect(
        await reopened.dispatch(
          notice,
          now: due,
          handoff: (_) async {
            attempts++;
            return true;
          },
        ),
        isFalse,
      );
      expect(attempts, 2);
    },
    skip: !Platform.isWindows,
  );

  test('snooze is a distinct durable delivery and clearing the prior delay preserves a newer request', () async {
    final root = await Directory.systemTemp.createTemp('r2-snooze-');
    final path = '${root.path}/fixture.db';
    var db = await FocusFlowDatabase.open(path: path);
    addTearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });
    final source = eventFor(plan)!;
    final first = R2SnoozedNotice(
      source: source,
      fireAt: due.add(const Duration(minutes: 10)),
    );
    final later = R2SnoozedNotice(
      source: source,
      fireAt: due.add(const Duration(minutes: 20)),
    );
    final ledger = R2NoticeLedger(db.db);
    await ledger.ensure();
    var sent = 0;
    Future<bool> send(R2Notice _) async {
      sent++;
      return true;
    }

    expect(await ledger.dispatch(source, now: due, handoff: send), isTrue);
    await ledger.scheduleSnooze(first);
    await db.close();
    db = await FocusFlowDatabase.open(path: path);
    final reopened = R2NoticeLedger(db.db);
    await reopened.ensure();
    expect(await reopened.readySnoozes(start: due, end: first.fireAt), isEmpty);
    final ready = (await reopened.readySnoozes(
      start: due,
      end: first.fireAt.add(const Duration(microseconds: 1)),
    )).single;
    expect(ready.source.key, source.key);
    expect(ready.fireAt, first.fireAt);
    final presentation = ready.presentation(source.title);
    expect(presentation.key, isNot(source.key));
    expect(
      await reopened.dispatch(presentation, now: first.fireAt, handoff: send),
      isTrue,
    );
    expect(
      await reopened.dispatch(presentation, now: first.fireAt, handoff: send),
      isFalse,
    );
    expect(sent, 2);
    await reopened.scheduleSnooze(later);
    await reopened.clearSnooze(ready);
    final remaining = (await reopened.readySnoozes(
      start: due,
      end: later.fireAt.add(const Duration(microseconds: 1)),
    )).single;
    expect(remaining.fireAt, later.fireAt);
    await reopened.clearSnooze(remaining);
    expect(
      await reopened.readySnoozes(
        start: due,
        end: later.fireAt.add(const Duration(minutes: 1)),
      ),
      isEmpty,
    );
  }, skip: !Platform.isWindows);
  test('history contains only accepted deliveries and survives reopen with read status', () async {
    final root = await Directory.systemTemp.createTemp('r2-history-');
    final path = root.path + '/fixture.db';
    var db = await FocusFlowDatabase.open(path: path);
    addTearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });
    final original = eventFor(plan)!;
    var ledger = R2NoticeLedger(db.db);
    await ledger.ensure();
    await ledger.dispatch(original, now: due, handoff: (_) async => false);
    expect(await ledger.recentHistory(), isEmpty);
    expect(
      await ledger.dispatch(original, now: due, handoff: (_) async => true),
      isTrue,
    );
    final pending = R2SnoozedNotice(
      source: original,
      fireAt: due.add(const Duration(minutes: 10)),
    );
    await ledger.scheduleSnooze(pending);
    expect((await ledger.recentHistory()).single.isRead, isFalse);
    expect(await ledger.markHistoryRead(original.key, now: due), isTrue);
    expect(await ledger.markHistoryRead(original.key, now: due), isFalse);
    await db.close();

    db = await FocusFlowDatabase.open(path: path);
    ledger = R2NoticeLedger(db.db);
    await ledger.ensure();
    final read = (await ledger.recentHistory()).single;
    expect(
      (read.title, read.targetId, read.isRead),
      (original.title, plan.id, true),
    );
    expect(
      await ledger.dispatch(original, now: due, handoff: (_) async => true),
      isFalse,
    );
    final delay = (await ledger.readySnoozes(start: due, end: plan.at)).single;
    final attempt = delay.presentation(original.title);
    expect(
      await ledger.dispatch(
        attempt,
        now: delay.fireAt,
        handoff: (_) async => true,
      ),
      isTrue,
    );
    final recent = await ledger.recentHistory();
    expect(recent.map((item) => item.key), [attempt.key, original.key]);
    expect(recent.map((item) => item.isRead), [false, true]);
    expect(await ledger.markHistoryRead(null, now: plan.at), isTrue);
    expect((await ledger.recentHistory()).every((item) => item.isRead), isTrue);
  }, skip: !Platform.isWindows);

  test('ambiguous handoff survives restart without visible history or duplicate dispatch', () async {
    final root = await Directory.systemTemp.createTemp('r2-history-ambiguous-');
    final db = await FocusFlowDatabase.open(path: root.path + '/fixture.db');
    addTearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });
    final ledger = R2NoticeLedger(db.db);
    await ledger.ensure();
    final source = eventFor(plan)!;
    await expectLater(
      ledger.dispatch(
        source,
        now: due,
        handoff: (_) async {
          throw StateError('Native reply lost');
        },
      ),
      throwsStateError,
    );
    final reopen = R2NoticeLedger(db.db);
    await reopen.ensure();
    expect(await reopen.recentHistory(), isEmpty);
    expect(
      await reopen.dispatch(source, now: due, handoff: (_) async => true),
      isFalse,
    );
  }, skip: !Platform.isWindows);
}
