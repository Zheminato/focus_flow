import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/plans/r2/intake/natural_plan_parser.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_note_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/quick_record/r2/desktop_quick_record.dart';
import 'package:focus_flow/features/quick_record/r2/quick_record_plan_session.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:focus_flow/features/reminders/r2/reminder_defaults.dart';

void main() {
  test('quick plan category is reviewed, handed off and persisted', () async {
    final folder = await Directory.systemTemp.createTemp('r2-quick-category-');
    final db = await FocusFlowDatabase.open(path: '${folder.path}/test.db');
    addTearDown(() async {
      await db.close();
      await folder.delete(recursive: true);
    });
    final state = AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(),
      noteRepository: await SqliteNoteRepository.load(db),
      planRepository: await SqlitePlanRepository.load(db),
    );
    addTearDown(state.dispose);
    final session = QuickRecordPlanSession(
      state,
      clock: () => DateTime(2026, 12, 3, 9),
    );
    Future<Map<String, Object>> native(
      Quadrant quadrant, {
      bool confirm = false,
    }) => session.handle(
      mode: 'plan-manual',
      raw: 'Quick category',
      schedule: '2026-12-04 10:15',
      quadrant: quadrant,
      confirmed: confirm,
      useDefaultReminder: false,
    );
    expect((await native(Quadrant.unclassified))['preview'], true);
    expect(
      (await native(Quadrant.urgentImportant, confirm: true))['ok'],
      false,
    );
    expect(await db.countRows('plans'), 0);
    final draft = session
        .handoff(
          mode: 'plan-manual',
          raw: 'Quick category',
          schedule: '2026-12-04 10:15',
          useDefaultReminder: false,
          quadrant: Quadrant.unclassified,
        )!
        .draft;
    expect(
      draft.value<Quadrant>(PlanIntakeField.quadrant),
      Quadrant.unclassified,
    );
    expect((await native(Quadrant.unclassified, confirm: true))['ok'], true);
    expect(await db.countRows('plans'), 1);
    final reopened = await SqlitePlanRepository.load(db);
    expect(reopened.readAll().single.quadrant, Quadrant.unclassified);

    final saved = state.planById(reopened.readAll().single.id)!;
    expect(
      await state.savePlanEditCommitted(
        expectedPlan: saved,
        editSeries: false,
        title: saved.title,
        at: saved.at,
        note: saved.note,
        quadrant: Quadrant.urgentNotImportant,
        schedule: saved.schedule,
        deadline: saved.deadline,
        deadlineHasTime: saved.deadlineHasTime,
      ),
      isTrue,
    );
    final edited = (await SqlitePlanRepository.load(db)).readAll().single;
    expect(edited.id, saved.id);
    expect(edited.quadrant, Quadrant.urgentNotImportant);
    expect(edited.at, saved.at);
  });
  test(
    'quick save defaults to raw notes and explicit plans use shared validation',
    () async {
      final folder = await Directory.systemTemp.createTemp('r2-quick-record-');
      final db = await FocusFlowDatabase.open(path: '${folder.path}/test.db');
      addTearDown(() async {
        await db.close();
        await folder.delete(recursive: true);
      });
      final state = AppState.withRepositories(
        taskRepository: InMemoryTaskRepository(),
        noteRepository: await SqliteNoteRepository.load(db),
        planRepository: await SqlitePlanRepository.load(db),
      );
      addTearDown(state.dispose);
      final now = DateTime(2026, 12, 3, 9);
      Future<Object?> send(String mode, String content) async =>
          (await DesktopQuickRecord.submit(
            state,
            mode: mode,
            raw: content,
            now: now,
          ))['ok'];
      const content = ' 明天上午九点复习控制系统\r\n旁注 ';
      expect(await send('note', content), isTrue);
      expect(state.notes.single.content, content);
      expect(await db.countRows('plans'), 0);
      expect(await send('plan', '控制系统第 5 章'), isFalse);
      expect(await db.countRows('plans'), 0);
      expect(await send('plan', '明天上午九点复习控制系统'), isTrue);
      expect(
        state.plansOn(DateTime(2026, 12, 4)).single.quadrant,
        Quadrant.importantNotUrgent,
      );
      expect(state.plansOn(DateTime(2026, 12, 4)).single.title, '复习控制系统');
      expect(await db.countRows('plans'), 1);
      expect(await db.countRows('inbox_notes'), 1);
      expect(await send('other', '明天上午九点复习控制系统'), isFalse);
      SharedPreferences.setMockInitialValues({});
      var clock = now;
      final session = QuickRecordPlanSession(state, clock: () => clock);
      Future<Map<String, Object>> preview(
        String mode,
        String raw, {
        String schedule = '',
        bool confirmed = false,
      }) => session.handle(
        mode: mode,
        raw: raw,
        schedule: schedule,
        confirmed: confirmed,
      );
      const smart = '明天下午三点写质检报告，明天晚上六点截止';
      final reviewed = await preview('plan', smart);
      expect(reviewed['preview'], true);
      expect(reviewed['message'], contains('安排 2026-12-04 15:00'));
      expect(reviewed['message'], contains('截止 2026-12-04 18:00'));
      expect(await db.countRows('plans'), 1);
      expect((await preview('plan', '改了原文', confirmed: true))['ok'], false);
      expect(await db.countRows('plans'), 1);
      await preview('plan', smart);
      clock = DateTime(2026, 12, 4, 0, 1);
      expect((await preview('plan', smart, confirmed: true))['ok'], true);
      expect(state.plansOn(DateTime(2026, 12, 4)).length, 2);
      expect((await preview('plan', smart, confirmed: true))['ok'], false);
      expect(await db.countRows('plans'), 2);
      const literal = '第5章：2026-02-31';
      expect(
        (await preview(
          'plan-manual',
          literal,
          schedule: '2026-02-31 15:00',
        ))['ok'],
        false,
      );
      expect(
        (await preview(
          'plan-manual',
          literal,
          schedule: '2026-12-05 17:05',
        ))['preview'],
        true,
      );
      expect(await db.countRows('plans'), 2);
      expect(
        (await preview(
          'plan-manual',
          literal,
          schedule: '2026-12-05 17:05',
          confirmed: true,
        ))['ok'],
        true,
      );
      expect(state.plansOn(DateTime(2026, 12, 5)).single.title, literal);
      expect(await db.countRows('plans'), 3);
      const repeat = '每个月最后一天晚上八点盘点，提前15分钟提醒';
      final blocked = await preview('plan', repeat);
      expect(blocked['preview'], isNull);
      expect(blocked['message'], contains('2026-12-31 20:00'));
      expect(await db.countRows('plans'), 3);
      final reviewedRule = await preview(
        'plan',
        repeat,
        schedule: '2026-12-31 20:00',
      );
      expect(reviewedRule['preview'], true);
      expect(reviewedRule['message'], contains('每月最后一天'));
      expect(reviewedRule['message'], contains('提前 15 分钟'));
      expect(await db.countRows('plans'), 3);
      expect(
        (await preview(
          'plan',
          repeat,
          schedule: '2026-12-31 20:00',
          confirmed: true,
        ))['ok'],
        true,
      );
      final instance = state.plansOn(DateTime(2026, 12, 31)).single;
      expect(instance.title, '盘点');
      expect(instance.effectiveReminderRules.single.minutes, 15);

      const changing = '明天上午十点做版本验证';
      Future<Map<String, Object>> versioned(
        String text,
        int generation, {
        bool save = false,
      }) => session.handle(
        mode: 'plan',
        raw: text,
        schedule: '',
        confirmed: save,
        revision: generation,
      );
      final beforeVersioned = await db.countRows('plans');
      final obsolete = versioned(changing, 9);
      final latest = versioned('明天下午两点做版本验证', 10);
      expect((await obsolete)['preview'], isNull);
      expect((await latest)['preview'], true);
      expect(await db.countRows('plans'), beforeVersioned);

      expect((await versioned(changing, 11))['preview'], true);
      expect((await versioned(changing, 9, save: true))['ok'], false);
      expect(await db.countRows('plans'), beforeVersioned);
      expect((await versioned(changing, 11, save: true))['ok'], true);
      expect((await versioned(changing, 11, save: true))['ok'], false);
      expect(await db.countRows('plans'), beforeVersioned + 1);

      const invalid = '明天写文档，截止时间是明晚18:00';
      expect((await versioned(invalid, 12))['preview'], isNull);
      expect((await versioned(invalid, 12, save: true))['ok'], false);
      expect(await db.countRows('plans'), beforeVersioned + 1);

      final initial = session.handoff(
        mode: 'plan',
        raw: repeat,
        schedule: '2026-02-31 15:00',
        useDefaultReminder: false,
      )!;
      expect(initial.draft.rawText, repeat);
      expect(initial.unacceptedSchedule, '2026-02-31 15:00');
      expect(initial.draft.defaultReminderMinutes, isNull);
      expect(initial.draft.defaultReminderResolved, true);
      final beforeHandoff = await db.countRows('plans');
      initial.draft = const NaturalPlanParser().parse(
        '明天下午四点完善备忘',
        now: initial.now,
      );
      expect(
        identical(
          session.handoff(
            mode: 'plan',
            raw: repeat,
            schedule: '2026-02-31 15:00',
            useDefaultReminder: false,
          ),
          initial,
        ),
        true,
      );
      final changed = session.handoff(
        mode: 'plan',
        raw: repeat,
        schedule: '2026-12-31 20:00',
        useDefaultReminder: false,
      )!;
      expect(changed.draft.rawText, repeat);
      expect(
        changed.draft.value<DateTime>(PlanIntakeField.scheduleDate),
        DateTime(2026, 12, 31),
      );
      expect(changed.draft.title, '盘点');
      expect(await db.countRows('plans'), beforeHandoff);

      await R2ReminderDefaults.write(30);
      final withDefault = await session.handle(
        mode: 'plan-manual',
        raw: '默认可排除',
        schedule: '2026-12-06 15:00',
        confirmed: false,
      );
      expect(withDefault['message'], contains('默认提醒'));
      final omit = await session.handle(
        mode: 'plan-manual',
        raw: '默认可排除',
        schedule: '2026-12-06 15:00',
        confirmed: false,
        useDefaultReminder: false,
      );
      expect(omit['message'], isNot(contains('默认提醒')));
      expect(
        (await session.handle(
          mode: 'plan-manual',
          raw: '默认可排除',
          schedule: '2026-12-06 15:00',
          confirmed: true,
          useDefaultReminder: false,
        ))['ok'],
        true,
      );
      expect(
        state.plansOn(DateTime(2026, 12, 6)).single.effectiveReminderRules,
        isEmpty,
      );
    },
    skip: !Platform.isWindows,
  );
}
