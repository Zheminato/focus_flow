import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/r2/data_baseline.dart';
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
    'completion repeat MCP revision preserves history and remaining count',
    () async {
      SharedPreferences.setMockInitialValues({});
      final scratch = await Directory.systemTemp.createTemp(
        'focusflow-r2-chain-mcp-',
      );
      addTearDown(() async {
        final temp = await Directory.systemTemp.resolveSymbolicLinks();
        final actual = await scratch.resolveSymbolicLinks();
        final verified = Directory(actual);
        if (verified.parent.path == temp &&
            verified.uri.pathSegments
                .where((p) => p.isNotEmpty)
                .last
                .startsWith('focusflow-r2-chain-mcp-')) {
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
      var now = DateTime(2027, 3, 2, 12, 30);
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
        clock: () => now,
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

      final chain = await call('preview_plan_intake', {
        'requestId': 'chain-revision',
        'text': '明天晚上八点打扫寝室，每次完成后隔三天再安排一次',
      });
      expect(chain['canSubmit'], true);
      final template =
          (await call('commit_plan_intake', {
                'requestId': 'chain-revision',
                'revision': chain['revision'],
                'accept': true,
              }))['entry']
              as Map;
      final root = template['id'] as String;
      String instance(int ordinal) =>
          PlanEntry.chainOccurrenceId(root, ordinal);
      Future<void> complete(int ordinal) async {
        final result = await call('change_completion_repeat_occurrence', {
          'id': instance(ordinal),
          'action': 'complete',
        });
        expect(result['saved'], true, reason: result.toString());
      }

      await complete(1);
      expect(app.planById(instance(2))?.day, DateTime(2027, 3, 5));
      final previous = app.planById(instance(1))!.toJson();
      final start = DateTime(2027, 3, 5, 20);
      final revision = {
        'id': instance(2),
        'title': 'Revised follow-up',
        'note': 'Remaining tail only',
        'quadrant': 'unclassified',
        'at': start.toUtc().toIso8601String(),
        'deadline': '2027-03-05',
        'interval': 5,
        'count': 2,
      };
      final before = await db.db.query('plans', orderBy: 'id');
      await call('revise_completion_series', {
        ...revision,
        'id': root,
      }, error: true);
      await call('revise_completion_series', {
        ...revision,
        'id': instance(1),
      }, error: true);
      await call('revise_completion_series', {
        ...revision,
        'deadline': '2027-03-04',
      }, error: true);
      expect(prompts, 0);
      expect(
        (await call('revise_completion_series', revision))['approved'],
        false,
      );
      expect(prompts, 1);
      expect(await db.db.query('plans', orderBy: 'id'), before);
      allow = true;

      final revised = await call('revise_completion_series', revision);
      expect(revised['saved'], true);
      expect(revised['entry']['id'], instance(2));
      expect(revised['entry']['quadrant'], 'unclassified');
      expect(revised['series']['id'], root);
      expect(app.planById(instance(1))!.toJson(), previous);
      expect(app.planById(instance(2))?.title, 'Revised follow-up');
      final stored = await SqlitePlanRepository.load(db);
      expect(stored.findById(instance(2))?.title, 'Revised follow-up');
      expect(stored.findById(instance(2))?.deadline, DateTime(2027, 3, 5));
      now = start;
      await complete(2);
      expect(app.planById(instance(3))?.day, DateTime(2027, 3, 10));
      expect(app.planById(instance(3))?.title, 'Revised follow-up');
      expect(app.planById(instance(3))?.quadrant.name, 'unclassified');
      now = DateTime(2027, 3, 10, 20);
      await complete(3);
      expect(app.planById(instance(4)), isNull);
      expect(app.planById(instance(1))!.toJson(), previous);
    },
  );
}
