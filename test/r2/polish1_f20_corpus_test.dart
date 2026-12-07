import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_note_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/plans/r2/intake/commit_plan_draft.dart';
import 'package:focus_flow/features/plans/r2/intake/natural_plan_parser.dart';
import 'package:focus_flow/features/plans/r2/recurrence/recurrence_engine.dart';
import 'package:focus_flow/shared/models/plan_reminder.dart';

typedef F = PlanIntakeField;
typedef K = PlanIntakeRepeatKind;

void main() {
  test('Polish1 corpus: preview safety, explicit confirmation and real SQLite', () async {
    final data = jsonDecode(
      await File('test/r2/fixtures/polish1_f20_corpus.json').readAsString(),
    ) as List<dynamic>;
    expect(data.map((c) => c['id']).toSet().length, 50);
    final root = await Directory.systemTemp.createTemp('r2-f20-corpus-');
    final db = await FocusFlowDatabase.open(path: '${root.path}/f20.db');
    final plans = await SqlitePlanRepository.load(db);
    final notes = await SqliteNoteRepository.load(db);
    final now = DateTime(2026, 12, 4, 18, 33);
    final state = AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(),
      noteRepository: notes,
      planRepository: plans,
      now: now,
    );
    addTearDown(() async {
      state.dispose();
      await db.close();
      await root.delete(recursive: true);
    });
    const parser = NaturalPlanParser();
    // No. 15 embeds a distinct second action in its alert. Don't create
    // a different plan silently; ask the user to resolve it.
    const blocked = {9, 10, 12, 15, 33, 39, 40, 41, 42, 43, 44, 50};
    const clarifyStart = {21, 22, 23, 24};
    const starts = <int, (int, int, int)>{
      1: (2026, 1204, 900),
      2: (2026, 1205, 510),
      3: (2026, 1206, 1140),
      4: (2026, 1210, 840),
      5: (2026, 1207, 540),
      6: (2026, 1206, 960),
      7: (2026, 1204, 840),
      8: (2026, 1205, 540),
      11: (2026, 1205, 900),
      13: (2026, 1205, 900),
      14: (2026, 1206, 600),
      16: (2026, 1205, 540),
      17: (2026, 1205, 420),
      18: (2026, 1204, 1320),
      19: (2026, 1207, 1200),
      20: (2026, 1207, 900),
      21: (2026, 1215, 1200),
      22: (2026, 1231, 1260),
      23: (2026, 1214, 600),
      24: (2027, 1201, 540),
      25: (2026, 1205, 1140),
      26: (2026, 1205, 1200),
      27: (2026, 1205, 1200),
      28: (2026, 1204, 960),
      29: (2026, 1205, 480),
      30: (2026, 1207, 540),
      31: (2026, 1205, 1230),
      32: (2026, 1204, 1110),
      34: (2026, 1204, 1155),
      35: (2026, 1205, 900),
      36: (2026, 1204, 1200),
      37: (2026, 1205, 570),
      38: (2026, 1204, 930),
      45: (2026, 1204, 1380),
      46: (2027, 101, 540),
      47: (2026, 1205, 900),
      48: (2026, 1204, 1200),
      49: (2026, 1205, 960),
    };
    const dues = <int, (int, int?)>{
      7: (1204, 1080),
      8: (1206, 1320),
      9: (1204, 1080),
      10: (1209, 1200),
      11: (1210, null),
      12: (1206, null),
      16: (1205, 1080),
      30: (1207, 1020),
      38: (1204, 1080),
      43: (1205, 1020),
      45: (1205, 60),
    };
    const titles = <int, String>{
      7: '写实验报告',
      9: '把计算机控制系统过一遍',
      17: '背单词',
      19: '学习STM32',
      20: '开例会',
      21: '检查本月支出',
      22: '做月度总结',
      23: '开组会',
      25: '复习',
      26: '刷面试题',
      27: '打扫寝室',
      28: '复习单词',
      29: '背英语单词',
      34: '把课设代码再过一遍',
      35: '学习STM32F407的CAN2通信',
      36: '复习计算机控制系统第3章，完成20道题',
      37: '调试 ROS2 Humble 的导航节点',
      38: '修改BMS-48Pro代码',
      46: '制定新年计划',
      47: '观看电影《明日边缘》',
      48: '学习24小时制时间转换算法',
      49: '复习课设',
    };
    const expectedKinds = <int, K>{
      17: K.daily,
      18: K.workdays,
      19: K.weekly,
      20: K.weekly,
      21: K.monthly,
      22: K.monthlyLastDay,
      23: K.monthlyNthWeekday,
      24: K.yearly,
      25: K.daily,
      26: K.daily,
      27: K.afterCompletion,
      28: K.afterCompletion,
      29: K.daily,
    };
    DateTime day(int year, int md) => DateTime(year, md ~/ 100, md % 100);
    for (final spec in data) {
      final id = spec['id'] as String;
      final number = int.parse(id.substring(3));
      final raw = switch (number) {
        49 => '明天下午三点复习',
        50 => '明天上午九点开会',
        _ => spec['raw'] as String,
      };
      final manual = <F, Object>{
        if (number == 49) ...{F.title: '复习课设', F.scheduleTime: 960},
      };
      final dismissed = {if (number == 50) F.scheduleTime};
      PlanIntakeDraft draft() => parser.parse(
        raw,
        now: now,
        context: {F.scheduleDate: DateTime(2026, 12, 4)},
        manual: manual,
        dismissed: dismissed,
      );
      var preview = draft();
      expect(preview.rawText, raw, reason: id);
      if (titles.containsKey(number))
        expect(preview.title, titles[number], reason: id);
      if (dues[number] case (final date, final minute)) {
        expect(
          preview.value<DateTime>(F.deadlineDate),
          day(2026, date),
          reason: id,
        );
        expect(preview.value<int>(F.deadlineTime), minute, reason: id);
      }
      if (expectedKinds.containsKey(number)) {
        expect(
          preview.value<PlanIntakeRepeat>(F.repeat)?.kind,
          expectedKinds[number],
          reason: id,
        );
      }
      if (starts[number] case (final year, final date, final minutes)) {
        expect(
          preview.value<DateTime>(F.scheduleDate),
          day(year, date),
          reason: id,
        );
        expect(preview.value<int>(F.scheduleTime), minutes, reason: id);
      }
      final before = await db.countRows('plans');
      if (blocked.contains(number) || clarifyStart.contains(number)) {
        expect(preview.canSubmit, isFalse, reason: id);
        expect(await commitR2PlanDraft(state, preview), isNull, reason: id);
        expect(await db.countRows('plans'), before, reason: id);
        if (blocked.contains(number)) continue;
        // Structured confirmation models the data handoff, not physical UI clicks.
        manual[F.scheduleDate] = preview.value<DateTime>(F.scheduleDate)!;
        preview = draft();
      }
      expect(
        preview.canSubmit,
        isTrue,
        reason:
            '$id ${preview.issues.map((i) => i.code).join(",")} ${preview.missing}',
      );
      final saved = await commitR2PlanDraft(state, preview);
      expect(saved, isNotNull, reason: id);
      final restored = (await SqlitePlanRepository.load(db))
          .readAll()
          .singleWhere((p) => p.id == saved!.id);
      expect(restored.at, saved!.at, reason: id);
      expect(restored.title, preview.title, reason: id);
      expect(restored.deadline, saved.deadline, reason: id);
      expect(
        await db.countRows('plans'),
        before + (expectedKinds[number] == K.afterCompletion ? 2 : 1),
        reason: id,
      );
      final recurrence = restored.recurrenceSpec == null
          ? null
          : RecurrenceRule.decode(restored.recurrenceSpec!);
      switch (number) {
        case 13:
          expect(restored.effectiveReminderRules, [
            const PlanReminder.scheduled(30),
          ]);
        case 14:
          expect(restored.effectiveReminderRules.toSet(), {
            const PlanReminder.scheduled(1440),
            const PlanReminder.scheduled(60),
          });
        case 16:
          expect(restored.effectiveReminderRules, [
            const PlanReminder.deadline(120),
          ]);
        case 20:
          expect(recurrence?.interval, 2);
          expect(recurrence?.weekdays, {1});
        case 22:
          expect(recurrence?.monthlyPattern, MonthlyPattern.lastDay);
        case 23:
          expect(recurrence?.monthlyPattern, MonthlyPattern.nthWeekday);
          expect(recurrence?.nth, 2);
          expect(recurrence?.weekday, 1);
        case 25:
          expect(recurrence?.count, 10);
        case 26:
          expect(recurrence?.until, DateTime(2026, 12, 20));
          expect(restored.deadline, isNull);
        case 28:
          expect(recurrence?.frequency, RecurrenceFrequency.afterCompletion);
          expect(recurrence?.interval, 2);
      }
    }
  }, skip: !Platform.isWindows);
}
