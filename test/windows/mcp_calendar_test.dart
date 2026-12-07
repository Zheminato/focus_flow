import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/sqlite_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_note_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_timer_group_repository.dart';
import 'package:focus_flow/features/mcp/focus_flow_mcp_tools.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/data/sqlite_timer_state_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:focus_flow/shared/models/quadrant.dart';

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('real repository: batch of 50, readback, exact retries, validation and confirmed cleanup', () async {
    SharedPreferences.setMockInitialValues({});
    final scratch = await Directory.systemTemp.createTemp(
      'focusflow-calendar-mcp-',
    );
    addTearDown(() => scratch.delete(recursive: true));
    final path = scratch.uri.resolve('test.db').toFilePath();
    final db = await FocusFlowDatabase.open(path: path);
    addTearDown(db.close);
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
      final reply = jsonDecode(await utf8.decoder.bind(response).join()) as Map;
      final result = reply['result'] as Map;
      expect(result['isError'] == true, error, reason: result.toString());
      return error
          ? result
          : jsonDecode(result['content'][0]['text'] as String) as Map;
    }

    final rows = List.generate(
      50,
      (i) => {
        'title': 'Test event $i',
        'at': DateTime.utc(
          2027,
          1,
          5,
          8,
        ).add(Duration(hours: i)).toIso8601String(),
        'note': 'demo',
      },
    );
    final range = {
      'start': '2027-01-01T00:00:00Z',
      'end': '2027-02-01T00:00:00Z',
      'batchId': 'test-batch',
      'limit': 100,
    };
    app.addPlan(title: 'Unrelated', at: DateTime.utc(2027, 1, 5, 9).toLocal());
    await plans.flush();
    final args = {'batchId': 'test-batch', 'entries': rows};
    final saved = await call('create_calendar_entries', args);
    expect(saved['savedCount'], 50);
    expect(saved['missingIds'], isEmpty);
    final ids = (saved['ids'] as List).toSet();
    expect(ids, hasLength(50));
    final read =
        (await call('list_calendar_entries', range))['entries'] as List;
    expect(read.map((row) => row['id']).toSet(), ids);
    expect(read.map((row) => row['title']), contains('Test event 0'));
    expect((await call('create_calendar_entries', args))['ids'], saved['ids']);
    await call('create_calendar_entries', {
      'batchId': 'test-batch',
      'entries': [...rows, rows.first],
    }, error: true);
    await call('create_calendar_entries', {
      'batchId': 'test-batch',
      'entries': rows.take(49).toList(),
    }, error: true);
    await call('create_calendar_entries', {
      'batchId': 'bad-input',
      'entries': [
        rows.first,
        {'title': 'bad date', 'at': '2027-02-31T00:00:00Z'},
      ],
    }, error: true);
    expect(app.planCount, 51);
    final denied = await call('delete_calendar_batch', {
      'batchId': 'test-batch',
    });
    expect(denied['approved'], false);
    expect(denied['deletedCount'], 0);
    expect(app.planCount, 51);
    allow = true;
    final removed = await call('delete_calendar_batch', {
      'batchId': 'test-batch',
    });
    expect(removed['deletedCount'], 50);
    expect(removed['remainingIds'], isEmpty);
    expect(prompts, 2);
    expect(app.planCount, 1);
    final stored = await db.db.query('plans');
    expect(stored.single['title'], 'Unrelated');

    final plannerBatch = {
      'batchId': 'planner-v3',
      'entries': [
        {
          'title': 'Daily trial',
          'at': '2027-03-01T08:00:00Z',
          'schedule': 'daily',
        },
        {
          'title': 'Hard due',
          'at': '2027-03-01T08:00:00Z',
          'schedule': 'deadline',
          'deadline': '2027-03-01T09:00:00Z',
        },
        {
          'title': 'One-time',
          'at': '2027-03-01T10:00:00Z',
          'quadrant': 'unclassified',
        },
      ],
    };
    final seeded = await call('create_calendar_entries', plannerBatch);
    expect(seeded['savedCount'], 3);
    expect(
      (await call('create_calendar_entries', plannerBatch))['ids'],
      seeded['ids'],
    );
    await call('create_calendar_entries', {
      'batchId': 'bad-due',
      'entries': [
        {'title': 'valid', 'at': '2027-03-01T08:00:00Z'},
        {
          'title': 'bad deadline',
          'at': '2027-03-01T10:00:00Z',
          'schedule': 'deadline',
          'deadline': '2027-03-01T09:00:00Z',
        },
      ],
    }, error: true);
    final scope = {
      'start': '2027-03-01T00:00:00Z',
      'end': '2027-03-04T00:00:00Z',
      'batchId': 'planner-v3',
      'limit': 100,
    };
    final daily =
        (await call('list_calendar_entries', {
              ...scope,
              'schedule': 'daily',
            }))['entries']
            as List;
    expect(daily, hasLength(3));
    expect(daily.map((e) => e['id']).toSet(), hasLength(3));
    expect(daily.every((e) => e['seriesId'] == seeded['ids'][0]), true);
    final unclassifiedId = seeded['ids'][2] as String;
    final unclassified = await call('get_calendar_entry', {
      'id': unclassifiedId,
    });
    expect(unclassified['quadrant'], 'unclassified');
    expect(
      app.plansInQuadrant(Quadrant.unclassified).single.id,
      unclassifiedId,
    );
    final grouped = await call('update_calendar_entry', {
      'id': unclassifiedId,
      'quadrant': 'urgentNotImportant',
    });
    expect(grouped['quadrant'], 'urgentNotImportant');
    expect(app.plansInQuadrant(Quadrant.unclassified), isEmpty);
    expect(
      app.plansInQuadrant(Quadrant.urgentNotImportant).single.id,
      unclassifiedId,
    );
    final cleared = await call('update_calendar_entry', {
      'id': unclassifiedId,
      'quadrant': 'unclassified',
    });
    expect(cleared['quadrant'], 'unclassified');
    final reloaded = await SqlitePlanRepository.load(db);
    expect(reloaded.findById(unclassifiedId)?.quadrant, Quadrant.unclassified);

    final dayOneId = daily[0]['id'];
    final dayTwoId = daily[1]['id'];
    final dayThreeId = daily[2]['id'];
    final unchangedDue = await call('update_calendar_entry', {
      'id': seeded['ids'][1],
      'title': 'Edited hard due',
    });
    expect(unchangedDue['deadline'], '2027-03-01T09:00:00.000Z');
    await call('update_calendar_entry', {
      'id': seeded['ids'][0],
      'title': 'Should remain unchanged',
      'status': 'completed',
    }, error: true);
    expect(
      (await call('get_calendar_entry', {'id': seeded['ids'][0]}))['title'],
      'Daily trial',
    );
    await call('delete_calendar_entry', {'id': dayThreeId}, error: true);
    expect(
      (await call('get_calendar_entry', {'id': dayOneId}))['status'],
      'pending',
    );
    expect(
      (await call('set_calendar_status', {
        'id': dayOneId,
        'status': 'completed',
      }))['status'],
      'completed',
    );
    expect(
      (await call('update_calendar_entry', {
        'id': dayOneId,
        'completed': false,
      }))['status'],
      'pending',
    );
    expect(
      (await call('update_calendar_entry', {
        'id': dayOneId,
        'completed': true,
      }))['isDone'],
      true,
    );
    expect(
      (await call('get_calendar_entry', {'id': dayTwoId}))['status'],
      'pending',
    );
    await call('update_calendar_entry', {
      'id': dayTwoId,
      'schedule': 'single',
    }, error: true);
    expect(
      (await call('update_calendar_entry', {
        'id': dayTwoId,
        'title': 'Only one day',
      }))['title'],
      'Only one day',
    );
    expect(
      (await call('get_calendar_entry', {'id': dayThreeId}))['title'],
      'Daily trial',
    );
    expect(
      (await call('postpone_calendar_entry', {'id': dayTwoId}))['at'],
      '2027-03-03T08:00:00.000Z',
    );
    expect(
      (await call('set_calendar_status', {
        'id': dayThreeId,
        'status': 'abandoned',
      }))['status'],
      'abandoned',
    );
    final abandoned =
        (await call('list_calendar_entries', {
              ...scope,
              'status': 'abandoned',
            }))['entries']
            as List;
    expect(abandoned.map((e) => e['id']), [dayThreeId]);
    final moved = await call('postpone_calendar_entry', {
      'id': seeded['ids'][1],
    });
    expect(moved['at'], '2027-03-02T08:00:00.000Z');
    expect(moved['deadline'], '2027-03-01T09:00:00.000Z');
    final nextRepeat =
        (await call('list_calendar_entries', {
              'start': '2027-03-04T00:00:00Z',
              'end': '2027-03-05T00:00:00Z',
              'batchId': 'planner-v3',
              'schedule': 'daily',
            }))['entries']
            as List;
    expect(nextRepeat.single['status'], 'pending');
    expect(nextRepeat.single['title'], 'Daily trial');
    final plannerCleanup = await call('delete_calendar_batch', {
      'batchId': 'planner-v3',
    });
    expect(plannerCleanup['deletedCount'], 3);
    expect(plannerCleanup['remainingIds'], isEmpty);
    expect(plannerCleanup['archivedCount'], 1);
    expect(plannerCleanup['permanentlyDeletedCount'], 2);
    final remainingHistory =
        (await call('list_calendar_entries', scope))['entries'] as List;
    expect(
      remainingHistory,
      everyElement(
        predicate((Object? row) => row is Map && row['status'] != 'pending'),
      ),
    );
    expect(remainingHistory.map((row) => row['id']), contains(dayThreeId));
    expect(
      (await db.db.query('plans')).where((p) => p['title'] == 'Unrelated'),
      hasLength(1),
    );

    String localAt(int day, int hour) =>
        DateTime(2027, 3, day, hour).toUtc().toIso8601String();
    final workflow = await call('create_calendar_entries', {
      'batchId': 'workflow-v4',
      'entries': [
        {
          'title': 'Daily with optional date',
          'at': localAt(1, 16),
          'schedule': 'daily',
          'deadline': '2027-03-03',
        },
        {
          'title': 'Due this morning',
          'at': localAt(2, 9),
          'deadline': localAt(2, 10),
        },
        {'title': 'Undated due time', 'at': localAt(2, 14)},
      ],
    });
    expect(workflow['savedCount'], 3);
    final workflowRange = {
      'batchId': 'workflow-v4',
      'start': localAt(1, 0),
      'end': localAt(5, 0),
      'schedule': 'daily',
    };
    final projected =
        (await call('list_calendar_entries', workflowRange))['entries'] as List;
    expect(projected, hasLength(4));
    expect(projected[1]['deadlineHasTime'], false);
    expect(
      DateTime.parse(projected[1]['effectiveDeadline'] as String).toLocal(),
      DateTime(2027, 3, 3, 23, 59, 59, 999, 999),
    );
    final due = await call('get_calendar_entry', {'id': workflow['ids'][1]});
    expect(due['schedule'], 'deadline');
    expect(due['deadlineHasTime'], true);
    final actionable = await call('list_today_and_overdue', {'limit': 100});
    expect(actionable['date'], '2027-03-02');
    expect(
      (actionable['today'] as List).map((e) => e['id']),
      contains(workflow['ids'][2]),
    );
    expect(
      (actionable['overdue'] as List).map((e) => e['id']),
      contains(workflow['ids'][1]),
    );
    final dayBeforeDue = await call('list_today_and_overdue', {
      'date': '2027-03-01',
      'limit': 100,
    });
    expect(
      (dayBeforeDue['today'] as List).map((e) => e['id']),
      contains(projected[0]['id']),
    );
    final moving = projected[1]['id'];
    final stays = projected[2]['id'];
    final refused = await call('reschedule_calendar_entry', {
      'id': moving,
      'date': 'tomorrow',
    });
    expect(refused['moved'], false);
    expect(refused['reason'], 'conflict');
    expect((refused['conflicts'] as List).single['id'], stays);
    expect(
      (await call('get_calendar_entry', {'id': moving}))['at'],
      localAt(2, 16),
    );
    await call('update_calendar_entry', {
      'id': moving,
      'at': localAt(3, 16),
    }, error: true);
    final movedOccurrence = await call('reschedule_calendar_entry', {
      'id': moving,
      'date': 'tomorrow',
      'onConflict': 'keep_both',
    });
    expect(movedOccurrence['moved'], true);
    expect(movedOccurrence['targetDate'], '2027-03-03');
    expect(movedOccurrence['entry']['id'], moving);
    expect(movedOccurrence['entry']['at'], localAt(3, 16));
    expect(movedOccurrence['entry']['deadline'], projected[1]['deadline']);
    final sameDay =
        (await call('list_calendar_entries', {
              ...workflowRange,
              'start': localAt(3, 0),
              'end': localAt(4, 0),
            }))['entries']
            as List;
    expect(sameDay.map((e) => e['id']).toSet(), {moving, stays});
    expect(
      (await call('reschedule_calendar_entry', {
        'id': moving,
        'date': '2027-03-03',
      }))['reason'],
      'alreadyOnTarget',
    );
    expect(await call('skip_calendar_occurrence', {'id': stays}), {
      'id': stays,
      'skipped': true,
    });
    expect(
      (await call('get_calendar_entry', {'id': moving}))['status'],
      'pending',
    );
    expect(
      (await call('set_calendar_status', {
        'id': stays,
        'status': 'pending',
      }))['status'],
      'pending',
    );
    expect(
      (await call('update_calendar_entry', {
        'id': moving,
        'deadline': null,
      }))['deadline'],
      isNull,
    );
    expect(
      (await call('get_calendar_entry', {'id': stays}))['deadline'],
      projected[2]['deadline'],
    );
    final workflowCleanup = await call('delete_calendar_batch', {
      'batchId': 'workflow-v4',
    });
    expect(workflowCleanup['deletedCount'], 3);

    final task = await call('create_task', {'title': 'Simulated task'});
    final edited = await call('update_task', {
      'id': task['id'],
      'title': 'Renamed',
      'completed': true,
    });
    expect(edited['isDone'], true);
    final note = await call('create_note', {'content': 'Simulated note'});
    expect((await call('list_notes', {}))['notes'], hasLength(1));

    final req = {'id': note['id'], 'at': '2027-02-02T10:00:00Z'};
    final promoted = await call('promote_note_to_calendar', req);
    expect(promoted['originalRemoved'], false);
    expect(app.noteById(note['id'] as String), isNotNull);
    expect(
      (await call('promote_note_to_calendar', req))['entry']['id'],
      promoted['entry']['id'],
    );
    final week = await call('list_focus_history', {'period': 'week'});
    expect(week['period'], 'week');

    final group = await call('create_timer_group', {
      'title': 'Simulated group',
      'taskIds': [task['id']],
    });
    expect((await call('list_timer_groups', {}))['groups'], hasLength(1));
    final timerResult = await call('control_focus_timer', {
      'action': 'start_task',
      'taskId': task['id'],
    });
    expect(timerResult['status'], 'running');
    expect(
      (await call('control_focus_timer', {'action': 'pause'}))['status'],
      'paused',
    );

    await call('control_focus_timer', {
      'action': 'adjust_duration',
      'deltaMinutes': 1,
    }, error: true);
    await call('control_focus_timer', {'action': 'reset'});
    await call('control_focus_timer', {
      'action': 'set_mode',
      'mode': 'countdown',
    });
    await call('control_focus_timer', {
      'action': 'set_countdown',
      'minutes': 10,
    });
    await call('control_focus_timer', {'action': 'start'});
    final deltaRequest = {'action': 'adjust_duration', 'deltaMinutes': 1};
    final firstDelta = await call('control_focus_timer', deltaRequest);
    expect(firstDelta['targetSeconds'], 660);
    final secondDelta = await call('control_focus_timer', deltaRequest);
    expect(secondDelta['targetSeconds'], 720);
    expect(secondDelta['countdownPresetMinutes'], 10);
    expect((await timerStore.read())?['target'], 720);
    await call('control_focus_timer', {
      'action': 'adjust_duration',
      'deltaMinutes': 2,
    }, error: true);
    expect((await timerStore.read())?['target'], 720);
    await call('control_focus_timer', {'action': 'pause'});
    expect(
      (await call('control_focus_timer', {
        'action': 'adjust_duration',
        'deltaMinutes': -5,
      }))['targetSeconds'],
      420,
    );
    await call('control_focus_timer', {'action': 'reset'});

    expect((await call('delete_note', {'id': note['id']}))['deleted'], true);
    expect(
      (await call('delete_timer_group', {'id': group['id']}))['deleted'],
      true,
    );
    expect((await call('delete_task', {'id': task['id']}))['deleted'], true);
    expect(
      (await call('get_focus_statistics', {}))['todaySeconds'],
      isA<int>(),
    );
  }, skip: !Platform.isWindows);
}
