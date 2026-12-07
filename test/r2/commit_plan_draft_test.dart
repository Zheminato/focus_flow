import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_note_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/features/plans/r2/intake/commit_plan_draft.dart';
import 'package:focus_flow/features/plans/r2/intake/natural_plan_parser.dart';

void main() {
  test(
    'shared draft saves real plan or original inbox text without mixing them',
    () async {
      final root = await Directory.systemTemp.createTemp('r2-intake-entry-');
      final db = await FocusFlowDatabase.open(path: '${root.path}/test.db');
      addTearDown(() async {
        await db.close();
        await root.delete(recursive: true);
      });
      final plans = await SqlitePlanRepository.load(db);
      final notes = await SqliteNoteRepository.load(db);
      final now = DateTime(2026, 12, 3);
      final state = AppState.withRepositories(
        taskRepository: InMemoryTaskRepository(),
        noteRepository: notes,
        planRepository: plans,
        now: now,
      );
      addTearDown(state.dispose);
      const parser = NaturalPlanParser();
      const original = '  GPIO 第 5 章\n可能周末看看  ';
      expect(
        await commitR2PlanDraft(state, parser.parse(original, now: now)),
        isNull,
      );
      expect(await state.saveRawIntakeToInbox(original), isTrue);
      expect(
        (await SqliteNoteRepository.load(db)).readAll().single.content,
        original,
      );
      expect(await db.countRows('plans'), 0);
      final valid = parser.parse('明天上午9点复习控制系统', now: now);
      final saved = await commitR2PlanDraft(state, valid);
      expect(saved?.at, DateTime(2026, 12, 4, 9));
      expect(saved?.title, '复习控制系统');
      expect(await db.countRows('inbox_notes'), 1);
      expect(await db.countRows('plans'), 1);
    },
    skip: !Platform.isWindows,
  );
}
