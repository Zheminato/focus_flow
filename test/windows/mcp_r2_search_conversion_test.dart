import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/r2/data_baseline.dart';
import 'package:focus_flow/features/date_events/r2/date_event.dart';
import 'package:focus_flow/features/date_events/r2/date_event_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_note_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_timer_group_repository.dart';
import 'package:focus_flow/features/mcp/focus_flow_mcp_tools.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/data/sqlite_timer_state_store.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'R2 search and inbox conversion share live application data and undo',
    () async {
      SharedPreferences.setMockInitialValues({});
      final scratch = await Directory.systemTemp.createTemp(
        'focusflow-r2-search-mcp-',
      );
      addTearDown(() async {
        final temp = await Directory.systemTemp.resolveSymbolicLinks();
        final actual = await scratch.resolveSymbolicLinks();
        final verified = Directory(actual);
        if (verified.parent.path == temp &&
            verified.uri.pathSegments
                .where((p) => p.isNotEmpty)
                .last
                .startsWith('focusflow-r2-search-mcp-')) {
          await verified.delete(recursive: true);
        }
      });
      final path = scratch.uri.resolve('test.db').toFilePath();
      final db = await FocusFlowDatabase.open(path: path);
      addTearDown(db.close);
      await migrateR2Baseline(db.db);
      final tasks = await SqliteTaskRepository.load(db);
      final plans = await SqlitePlanRepository.load(db);
      final notes = await SqliteNoteRepository.load(db);
      final groups = await SqliteTimerGroupRepository.load(db);
      final sessions = await SqliteFocusSessionRepository.load(db);
      final app = AppState.withRepositories(
        taskRepository: tasks,
        planRepository: plans,
        noteRepository: notes,
        timerGroupRepository: groups,
        sessionRepository: sessions,
        now: DateTime.now(),
      );
      addTearDown(app.dispose);
      final timerStore = SqliteTimerStateStore(db);
      final timer = TimerController(store: timerStore);
      addTearDown(timer.dispose);
      var allow = false;
      var prompts = 0;
      const token =
          '1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef';
      final bridge = await startFocusFlowMcpBridge(
        token: token,
        appState: app,
        timerController: timer,
        database: db,
        tasks: tasks,
        plans: plans,
        notes: notes,
        groups: groups,
        sessions: sessions,
        listenPort: 0,
        enableR2Search: true,
        clock: () => DateTime(2027, 3, 2, 12, 30),
        confirm: (_, message) async {
          expect(message, isNotEmpty);
          prompts++;
          return allow;
        },
      );
      addTearDown(() => bridge.server.close(force: true));
      final service = Uri.http('127.0.0.1:${bridge.server.port}', '/mcp');
      final client = HttpOverrides.runWithHttpOverrides(
        () => HttpClient()..findProxy = ((_) => 'DIRECT'),
        _RealHttpOverrides(),
      );
      addTearDown(() => client.close(force: true));
      var nextId = 0;
      Future<Map> call(
        String name,
        Map<String, Object?> arguments, {
        bool error = false,
      }) async {
        final request = await client.postUrl(service);
        request.headers.contentType = ContentType.json;
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        request.write(
          jsonEncode({
            'jsonrpc': '2.0',
            'id': ++nextId,
            'method': 'tools/call',
            'params': {'name': name, 'arguments': arguments},
          }),
        );
        final response = await request.close();
        expect(response.statusCode, 200);
        final reply =
            jsonDecode(await utf8.decoder.bind(response).join()) as Map;
        final result = reply['result'] as Map;
        expect(result['isError'] == true, error, reason: result.toString());
        return error
            ? result
            : jsonDecode(result['content'][0]['text'] as String) as Map;
      }

      final note = await call('create_note', {'content': '独立随记：曙星样本'});
      final id = note['id'] as String;
      await R2DateEventRepository(db.db).create(
        R2DateEvent(
          id: 'synthetic-date',
          title: '曙星样本生日',
          originalDay: R2CivilDate(2030, 4, 3),
          kind: R2DateEventKind.birthday,
          archived: true,
        ),
      );
      final original = {'query': '曙星样本', 'source': 'inbox'};
      expect(
        (await call('search_focusflow', original))['results'],
        hasLength(1),
      );
      expect(
        (await call('search_focusflow', {
          'query': '生日',
          'source': 'dateEvent',
          'status': '已归档',
        }))['results'].single['id'],
        'synthetic-date',
      );
      expect(
        (await call('search_focusflow', {
          'query': '生日',
          'source': 'dateEvent',
          'includeArchived': false,
        }))['results'],
        isEmpty,
      );

      final convert = {
        'id': id,
        'at': '2030-04-03T12:00:00Z',
        'title': '曙星样本计划',
        'removeOriginal': true,
      };
      expect(
        (await call('promote_note_to_calendar', convert))['approved'],
        false,
      );
      expect(app.noteById(id)?.content, '独立随记：曙星样本');
      expect(app.searchablePlanRecords, isEmpty);

      allow = true;
      final promoted = await call('promote_note_to_calendar', convert);
      final planId = promoted['entry']['id'] as String;
      expect(promoted['originalRemoved'], true);
      expect(app.noteById(id), isNull);
      expect((await call('search_focusflow', original))['results'], isEmpty);
      expect(
        (await call('search_focusflow', {
          'query': '曙星样本',
          'source': 'plan',
          'status': '未完成',
        }))['results'].single['id'],
        planId,
      );
      expect(
        (await call('promote_note_to_calendar', convert))['replayed'],
        true,
      );
      expect(prompts, 2);
      expect(
        (await db.db.query('plans', where: 'id = ?', whereArgs: [planId])),
        hasLength(1),
      );

      allow = false;
      expect(
        (await call('undo_inbox_promotion', {'planId': planId}))['undone'],
        false,
      );
      expect(app.planById(planId), isNotNull);
      allow = true;
      expect(
        (await call('undo_inbox_promotion', {'planId': planId}))['undone'],
        true,
      );
      expect(app.planById(planId), isNull);
      expect(app.noteById(id)?.content, '独立随记：曙星样本');
      expect(
        (await call('search_focusflow', original))['results'].single['id'],
        id,
      );
      expect(
        (await db.db.query('plans', where: 'id = ?', whereArgs: [planId])),
        isEmpty,
      );
      expect(
        (await db.db.query('inbox_notes', where: 'id = ?', whereArgs: [id])),
        hasLength(1),
      );
      expect(
        (await call('undo_inbox_promotion', {'planId': planId}))['replayed'],
        true,
      );
      expect(prompts, 4);

      // Cross-repository listeners are the same ones used by the open GUI.
      final dateRepo = R2DateEventRepository(db.db);
      final updates = <int>[];
      dateRepo.revision.addListener(() => updates.add(dateRepo.revision.value));
      final eventArgs = {
        'requestId': 'dates-1',
        'title': '桌面联动',
        'day': '2030-05-06',
        'kind': 'birthday',
        'unit': 'weeks',
      };
      final event = (await call('create_date_event', eventArgs))['event'];
      final eventId = event['id'] as String;
      expect(event['annual'], true);
      expect((await call('create_date_event', eventArgs))['replayed'], true);
      expect(updates, hasLength(1));
      await call('update_date_event', {
        'id': eventId,
        'note': '复核提醒',
        'reminderMinutesOfDay': 615,
        'reminderLeadDays': 2,
      });
      expect((await dateRepo.get(eventId))?.reminderMinutesOfDay, 615);
      expect((await dateRepo.get(eventId))?.reminderLeadDays, 2);
      await call('set_date_event_archive', {'id': eventId, 'archived': true});
      expect((await dateRepo.get(eventId))?.archived, true);
      expect(
        (await call('list_date_events', {'archived': true}))['events'],
        hasLength(2),
      );
      final ordered = await call('reorder_date_events', {
        'archived': true,
        'ids': [eventId, 'synthetic-date'],
      });
      expect(ordered['events'].map((row) => row['id']), [
        eventId,
        'synthetic-date',
      ]);
      allow = false;
      expect(
        (await call('delete_date_event', {'id': eventId}))['deleted'],
        false,
      );
      expect(await dateRepo.get(eventId), isNotNull);
      allow = true;
      expect(
        (await call('delete_date_event', {'id': eventId}))['deleted'],
        true,
      );
      expect(await dateRepo.get(eventId), isNull);
      expect(updates, hasLength(5));

      // Blocking clock roles and stale/declined previews do not mutate DB.
      final unresolved = await call('preview_plan_intake', {
        'requestId': 'draft-unsafe',
        'text': '今天复习，截止时间是今天晚上18:00',
      });
      expect(unresolved['canSubmit'], false);
      await call('commit_plan_intake', {
        'requestId': 'draft-unsafe',
        'revision': unresolved['revision'],
        'accept': true,
      }, error: true);
      final first = await call('preview_plan_intake', {
        'requestId': 'draft-verified',
        'text': '明天下午三点梳理实验报告，晚上六点截止',
      });
      final resolved = await call('preview_plan_intake', {
        'requestId': 'draft-verified',
        'text': '明天下午三点梳理实验报告，晚上六点截止',
        'title': '实际可验收的计划',
        'quadrant': 'unclassified',
      });
      expect(resolved['canSubmit'], true);
      expect(resolved['fields']['quadrant']['value'], 'unclassified');
      await call('commit_plan_intake', {
        'requestId': 'draft-verified',
        'revision': first['revision'],
        'accept': true,
      }, error: true);
      expect(
        (await call('commit_plan_intake', {
          'requestId': 'draft-verified',
          'revision': resolved['revision'],
          'accept': false,
        }))['saved'],
        false,
      );
      expect(await db.db.query('plans'), isEmpty);
      final saves = await Future.wait([
        for (var i = 0; i < 2; i++)
          call('commit_plan_intake', {
            'requestId': 'draft-verified',
            'revision': resolved['revision'],
            'accept': true,
          }),
      ]);
      expect(saves.map((it) => it['entry']['id']).toSet(), {
        'plan_mcp_intake_draft-verified',
      });
      expect((await db.db.query('plans')).single['title'], '实际可验收的计划');
      expect(saves.map((it) => it['entry']['quadrant']).toSet(), {
        'unclassified',
      });
      expect((await db.db.query('plans')).single['quadrant'], 'unclassified');
      await call('preview_plan_intake', {
        'requestId': 'draft-bad-quadrant',
        'text': '明天下午三点整理资料',
        'quadrant': 'invalid',
      }, error: true);

      const intakeId = 'plan_mcp_intake_draft-verified';
      final reminders = {'id': intakeId, 'scope': 'one'};
      expect(
        (await call('replace_plan_reminders', {
          ...reminders,
          'rules': [
            {'basis': 'scheduled', 'minutes': 15},
            {'basis': 'deadline', 'minutes': 30},
          ],
        }))['saved'],
        true,
      );
      expect(
        (await call('list_plan_reminders', reminders))['rules'],
        hasLength(2),
      );
      final past = await call('replace_plan_reminders', {
        ...reminders,
        'rules': [
          {'basis': 'absolute', 'at': '2026-12-01T08:00:00Z'},
        ],
      });
      expect(past['requiresPastAcknowledgment'], true);
      expect(
        (await call('list_plan_reminders', reminders))['rules'],
        hasLength(2),
      );
      await call('replace_plan_reminders', {...reminders, 'rules': []});
      expect((await call('list_plan_reminders', reminders))['rules'], isEmpty);
      final linked = await call('start_plan_focus', {'id': intakeId});
      expect(linked['started'], true);
      expect(linked['timer']['linkedPlanId'], intakeId);
      expect(
        (await call('start_plan_focus', {'id': intakeId}))['alreadyActive'],
        true,
      );

      final repeat = await call('preview_plan_intake', {
        'requestId': 'repeat-1',
        'text': '明天9点写三期周报，每天重复，共3次',
      });
      expect(repeat['canSubmit'], true);
      final series = (await call('commit_plan_intake', {
        'requestId': 'repeat-1',
        'revision': repeat['revision'],
        'accept': true,
      }))['entry'];
      final nextDay = DateTime(2027, 3, 4, 10);
      final revised = await call('revise_fixed_series', {
        'id': series['id'],
        'scope': 'following',
        'effectiveFrom': '2027-03-04',
        'title': '调整后的周报',
        'note': '',
        'quadrant': 'unclassified',
        'at': nextDay.toUtc().toIso8601String(),
        'deadline': null,
        'recurrence': {'frequency': 'daily', 'count': 2},
      });
      expect(revised['saved'], true);
      expect(
        app
            .plansOn(DateTime(2027, 3, 4))
            .any(
              (entry) =>
                  entry.title == '调整后的周报' &&
                  entry.at.hour == 10 &&
                  entry.quadrant.name == 'unclassified',
            ),
        true,
      );
      expect(
        app
            .plansOn(DateTime(2027, 3, 3))
            .any(
              (entry) =>
                  entry.title == series['title'] &&
                  entry.quadrant.name == 'importantNotUrgent',
            ),
        true,
      );
      final chain = await call('preview_plan_intake', {
        'requestId': 'chain-1',
        'text': '明天晚上八点打扫寝室，每次完成后隔三天再安排一次',
      });
      expect(chain['canSubmit'], true);
      final template = (await call('commit_plan_intake', {
        'requestId': 'chain-1',
        'revision': chain['revision'],
        'accept': true,
      }))['entry'];
      final firstChain = PlanEntry.chainOccurrenceId(
        template['id'] as String,
        1,
      );
      final nextChain = PlanEntry.chainOccurrenceId(
        template['id'] as String,
        2,
      );
      expect(
        (await call('change_completion_repeat_occurrence', {
          'id': firstChain,
          'action': 'abandon',
        }))['saved'],
        false,
      );
      expect(app.planById(firstChain)?.status, PlanStatus.pending);
      expect(
        (await call('change_completion_repeat_occurrence', {
          'id': firstChain,
          'action': 'complete',
        }))['saved'],
        true,
      );
      expect(app.planById(firstChain)?.status, PlanStatus.completed);
      expect(app.planById(nextChain)?.day, DateTime(2027, 3, 5));
    },
  );
}
