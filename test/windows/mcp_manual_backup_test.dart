import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/app/state/manual_backup.dart';
import 'package:focus_flow/data/backup/backup_format.dart';
import 'package:focus_flow/data/backup/backup_service.dart';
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
import 'package:shared_preferences/shared_preferences.dart';

class _DirectHttp extends HttpOverrides {}

class _Fixture {
  _Fixture(
    this.db,
    this.tasks,
    this.plans,
    this.notes,
    this.groups,
    this.sessions,
    this.app,
    this.timer,
  );
  final FocusFlowDatabase db;
  final SqliteTaskRepository tasks;
  final SqlitePlanRepository plans;
  final SqliteNoteRepository notes;
  final SqliteTimerGroupRepository groups;
  final SqliteFocusSessionRepository sessions;
  final AppState app;
  final TimerController timer;

  static Future<_Fixture> open(File file) async {
    final db = await FocusFlowDatabase.open(path: file.path);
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
    );
    final store = SqliteTimerStateStore(db);
    app.attachBackupService(
      BackupService(
        database: db,
        tasks: tasks,
        plans: plans,
        notes: notes,
        groups: groups,
        sessions: sessions,
        timerStore: store,
        r2: true,
      ),
    );
    return _Fixture(
      db,
      tasks,
      plans,
      notes,
      groups,
      sessions,
      app,
      TimerController(store: store),
    );
  }

  Future<void> close() async {
    timer.dispose();
    app.dispose();
    await db.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('focus_flow/backup_destination');

  test(
    'local approval gates actual MCP backup and portable integrity checks',
    () async {
      SharedPreferences.setMockInitialValues({});
      final dir = await Directory.systemTemp.createTemp('focusflow-final-mcp-');
      addTearDown(() async {
        final parent = await Directory.systemTemp.resolveSymbolicLinks();
        final actual = Directory(await dir.resolveSymbolicLinks());
        if (actual.parent.path == parent &&
            actual.uri.pathSegments
                .where((s) => s.isNotEmpty)
                .last
                .startsWith('focusflow-final-mcp-')) {
          await actual.delete(recursive: true);
        }
      });
      final ready = await Directory.fromUri(dir.uri.resolve('export/'))
          .create();
      final a = await _Fixture.open(File.fromUri(dir.uri.resolve('a.db')));
      addTearDown(a.close);
      final bFile = File.fromUri(dir.uri.resolve('b.db'));
      final b = await _Fixture.open(bFile);
      var bClosed = false;
      addTearDown(() async {
        if (!bClosed) await b.close();
      });
      b.app.addNote('B sentinel');
      await b.notes.flush();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'publishNewBackup');
        final paths = (call.arguments as List).cast<String>();
        final source = File(paths[0]);
        final target = File(paths[1]);
        expect(
          source.parent.parent.path.toLowerCase(),
          (await ready.resolveSymbolicLinks()).toLowerCase(),
        );
        if (await target.exists()) return false;
        await source.rename(target.path);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      var prompt = 0;
      var picker = 0;
      var accept = false;
      String? localFolder;
      const token =
          '1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef';
      final bridge = await startFocusFlowMcpBridge(
        token: token,
        appState: a.app,
        timerController: a.timer,
        database: a.db,
        tasks: a.tasks,
        plans: a.plans,
        notes: a.notes,
        groups: a.groups,
        sessions: a.sessions,
        listenPort: 0,
        enableR2Search: true,
        confirm: (_, _) async {
          prompt++;
          return accept;
        },
        chooseBackupFolder: () async {
          picker++;
          return localFolder;
        },
      );
      addTearDown(() => bridge.server.close(force: true));
      final endpoint = Uri.http('127.0.0.1:${bridge.server.port}', '/mcp');
      final client = HttpOverrides.runWithHttpOverrides(
        () => HttpClient()..findProxy = ((_) => 'DIRECT'),
        _DirectHttp(),
      );
      addTearDown(() => client.close(force: true));
      var requestId = 0;
      Future<Map> call(
        String name, [
        Map args = const {},
        bool error = false,
      ]) async {
        final req = await client.postUrl(endpoint);
        req.headers.contentType = ContentType.json;
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        req.write(
          jsonEncode({
            'jsonrpc': '2.0',
            'id': ++requestId,
            'method': 'tools/call',
            'params': {'name': name, 'arguments': args},
          }),
        );
        final res = await req.close();
        expect(res.statusCode, 200);
        final response = jsonDecode(await utf8.decoder.bind(res).join()) as Map;
        final result = response['result'] as Map?;
        if (error) {
          expect(result?['isError'] == true || response['error'] != null, true);
          return response;
        }
        expect(result!['isError'], isNot(true), reason: result.toString());
        return jsonDecode(result['content'][0]['text'] as String) as Map;
      }

      await call('create_note', {'content': 'Synthetic A backup record'});
      const export = 'export_focusflow_backup';
      await call(export, {'path': r'C:\Windows'}, true);
      expect(prompt, 0);
      expect((await call(export))['approved'], false);
      expect(picker, 0);
      accept = true;
      expect((await call(export))['cancelled'], true);
      expect(await ready.list().length, 0);
      localFolder = ready.path;
      final receipt = await call(export);
      expect(receipt['exported'], true);
      final file = File(receipt['path'] as String);
      final bytes = await file.readAsBytes();
      expect(receipt['bytes'], bytes.length);
      expect(receipt['sha256'], sha256.convert(bytes).toString());
      expect(utf8.decode(bytes), isNot(contains(token)));
      await call(export, const {}, true);
      expect(await file.readAsBytes(), bytes);
      expect(await ready.list().length, 1);

      final tampered = Uint8List.fromList(
        utf8.encode(
          utf8
              .decode(bytes)
              .replaceFirst(
                'Synthetic A backup record',
                'Tampered backup record',
              ),
        ),
      );
      await expectLater(
        ManualBackup.read(Stream.value(tampered), allowR2: true),
        throwsA(isA<BackupException>()),
      );
      expect(b.notes.readAll().single.content, 'B sentinel');
      final checked = await ManualBackup.read(
        file.openRead().map(Uint8List.fromList),
        allowR2: true,
      );
      expect(checked.checksumVerified, true);
      // Dismiss the local preview in this fixture by not calling apply.
      expect(b.notes.readAll().single.content, 'B sentinel');
      await b.app.importBackup(checked.document);
      expect(b.notes.readAll().single.content, 'Synthetic A backup record');
      await b.close();
      bClosed = true;
      final reopened = await _Fixture.open(bFile);
      addTearDown(reopened.close);
      expect(
        reopened.notes.readAll().single.content,
        'Synthetic A backup record',
      );
      expect(await reopened.db.db.rawQuery('PRAGMA quick_check'), [
        {'quick_check': 'ok'},
      ]);
    },
    skip: !Platform.isWindows,
  );
}
