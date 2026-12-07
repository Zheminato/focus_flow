import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:focus_flow/data/backup/backup_service.dart';
import 'package:focus_flow/data/sync/http_webdav_transport.dart';
import 'package:focus_flow/features/timer/data/sqlite_timer_state_store.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/sqlite_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_note_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_timer_group_repository.dart';
import 'package:focus_flow/data/sync/sync_snapshot.dart';
import 'package:focus_flow/data/r2/data_baseline.dart';
import 'package:focus_flow/features/date_events/r2/date_event.dart';
import 'package:focus_flow/features/date_events/r2/date_event_repository.dart';
import 'package:focus_flow/data/sync/sync_store.dart';
import 'package:focus_flow/data/sync/webdav_config.dart';
import 'package:focus_flow/data/sync/webdav_sync_service.dart';
import 'package:focus_flow/data/sync/webdav_transport.dart';
import 'package:focus_flow/features/timer/domain/timer_mode.dart';
import 'package:focus_flow/shared/models/focus_session.dart';
import 'package:focus_flow/shared/models/plan_focus_link.dart';

class _FixtureConfig extends WebDavConfigStore {
  @override
  Future<WebDavConfig> load() async => const WebDavConfig(
    deviceId: 'station-b',
    deviceName: 'Test device',
    serverUrl: 'http://127.0.0.1:8123',
    username: 'fixture',
  );
  @override
  Future<String?> password() async => 'synthetic';
}

class _RealLoopbackHttp extends HttpOverrides {}

class _LocalDavConfig extends WebDavConfigStore {
  _LocalDavConfig(this.config);

  final WebDavConfig config;

  @override
  Future<WebDavConfig> load() async => config;

  @override
  Future<String?> password() async => 'local-fixture';
}

class _ProbeDav implements WebDavTransport {
  final paths = <String>[];
  @override
  Future<void> ensureDirectory(String path) async {
    paths.add(path);
  }

  @override
  Future<void> testConnection() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<List<WebDavEntry>> list(String path) async => [];
  @override
  Future<String> get(String path) async => throw StateError('No test file');
  @override
  Future<void> put(String path, String content) async {
    paths.add(path);
  }

  @override
  Future<void> delete(String path) async {
    paths.add(path);
  }
}

void main() {
  test('v2 framing cannot be read by v1; a v2 frame requires checksum', () {
    final now = DateTime(2026, 12, 3);
    final frame = SyncSnapshot(
      wireVersion: 2,
      deviceId: 'a',
      deviceName: 'Fixture',
      sequence: 1,
      exportedAt: now,
      entities: const [],
    );
    expect(() => SyncSnapshot.decode(frame.encode()), throwsFormatException);
    expect(
      SyncSnapshot.decode(frame.encode(), expectedWireVersion: 2).wireVersion,
      2,
    );
    final raw = jsonDecode(frame.encode()) as Map<String, Object?>;
    raw.remove('checksum');
    expect(
      () => SyncSnapshot.decode(jsonEncode(raw), expectedWireVersion: 2),
      throwsFormatException,
    );
  });

  test('v2 uses a separate DAV root and focus links survive merge without legacy writes', () async {
    final root = await Directory.systemTemp.createTemp('r2-sync-wire-');
    final db = await FocusFlowDatabase.open(path: '${root.path}/test.db');
    addTearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });
    final tasks = await SqliteTaskRepository.load(db);
    final plans = await SqlitePlanRepository.load(db);
    final notes = await SqliteNoteRepository.load(db);
    final groups = await SqliteTimerGroupRepository.load(db);
    final sessions = await SqliteFocusSessionRepository.load(db);
    final store = SyncStore(
      database: db,
      tasks: tasks,
      plans: plans,
      notes: notes,
      groups: groups,
      sessions: sessions,
      wireVersion: 2,
    );
    final app = AppState.withRepositories(
      taskRepository: tasks,
      noteRepository: notes,
      planRepository: plans,
      timerGroupRepository: groups,
      sessionRepository: sessions,
    );
    app.attachSyncStore(store);
    addTearDown(app.dispose);
    final transport = _ProbeDav();
    final dav = WebDavSyncService(
      state: app,
      configStore: _FixtureConfig(),
      transportFactory: (_, _) async => transport,
    );
    await dav.testConnection();
    expect(transport.paths.first, '/FocusFlow');
    expect(
      transport.paths
          .skip(1)
          .every((path) => path.startsWith('/FocusFlow/r2-v2')),
      isTrue,
    );
    final now = DateTime(2026, 12, 4, 9);
    const link = PlanFocusLink(
      planId: '@ffchain/unit/2',
      titleSnapshot: 'Original title',
    );
    final focus = FocusSession(
      id: 'history-1',
      taskTitleSnapshot: 'Task',
      mode: TimerMode.stopwatch,
      startedAt: now,
      endedAt: now.add(const Duration(seconds: 120)),
      actualFocusSeconds: 120,
      targetSeconds: 0,
      completionReason: FocusEndReason.earlyStop,
      createdAt: now,
      planLink: link,
    );
    SyncSnapshot make(int wire) => SyncSnapshot(
      wireVersion: wire,
      deviceId: 'device-a',
      deviceName: 'A',
      sequence: 1,
      exportedAt: now,
      entities: [
        SyncEntity(
          kind: 'sessions',
          id: focus.id,
          rev: 1,
          updatedAt: now,
          deleted: false,
          origin: 'device-a',
          payload: focus.toJson(),
        ),
      ],
    );
    await expectLater(store.merge(make(1)), throwsFormatException);
    expect(await db.countRows('focus_sessions'), 0);
    expect((await store.merge(make(2))).added, 1);
    await store.reloadAll();
    expect(sessions.readAll().single.planLink, link);
    final outgoing = await store.createSnapshot(
      deviceId: 'device-b',
      deviceName: 'B',
    );
    expect(outgoing.wireVersion, 2);
    expect(
      FocusSession.fromJson(outgoing.entities.single.payload)?.planLink,
      link,
    );
  }, skip: !Platform.isWindows);

  test('date events sync with reminders, archive and deletion across isolated databases', () async {
    final root = await Directory.systemTemp.createTemp('r2-sync-dates-');
    final source = await FocusFlowDatabase.open(path: '${root.path}/source.db');
    final target = await FocusFlowDatabase.open(path: '${root.path}/target.db');
    addTearDown(() async {
      await source.close();
      await target.close();
      await root.delete(recursive: true);
    });

    Future<SyncStore> store(FocusFlowDatabase db, int version) async =>
        SyncStore(
          database: db,
          tasks: await SqliteTaskRepository.load(db),
          plans: await SqlitePlanRepository.load(db),
          notes: await SqliteNoteRepository.load(db),
          groups: await SqliteTimerGroupRepository.load(db),
          sessions: await SqliteFocusSessionRepository.load(db),
          wireVersion: version,
        );
    await migrateR2Baseline(source.db);
    await migrateR2Baseline(target.db);
    final from = R2DateEventRepository(source.db, syncV2: true);
    final to = R2DateEventRepository(target.db, syncV2: true);
    final left = await store(source, 2);
    final right = await store(target, 2);
    final legacy = await store(target, 1);

    final original = R2DateEvent(
      id: 'event-1',
      title: 'Fixture anniversary',
      originalDay: R2CivilDate(2027, 2, 28),
      kind: R2DateEventKind.anniversary,
      annual: true,
      reminderMinutesOfDay: 540,
      note: 'isolated',
    );
    Future<SyncSnapshot> snapshot() async => SyncSnapshot.decode(
      (await left.createSnapshot(deviceId: 'sender', deviceName: 'A')).encode(),
      expectedWireVersion: 2,
    );
    await from.create(original);
    await from.seedSync();
    final created = await snapshot();
    expect(created.entities.single.rev, 1);
    final wrongVersion = SyncSnapshot(
      wireVersion: 1,
      deviceId: created.deviceId,
      deviceName: created.deviceName,
      sequence: created.sequence,
      exportedAt: created.exportedAt,
      entities: created.entities,
    );
    await expectLater(legacy.merge(wrongVersion), throwsFormatException);
    expect(await to.get(original.id), isNull);
    expect((await right.merge(created)).added, 1);
    final saved = (await to.get(original.id))!;
    expect(saved.originalDay.toString(), '2027-02-28');
    expect(saved.annual, isTrue);
    expect(saved.reminderMinutesOfDay, 540);
    expect(saved.note, 'isolated');

    final second = R2DateEvent(
      id: 'event-2',
      title: 'Second fixture',
      originalDay: R2CivilDate(2027, 1, 1),
      kind: R2DateEventKind.countdown,
    );
    await from.create(second);
    await from.reorder([second.id, original.id]);
    await right.merge(await snapshot());
    expect((await to.list()).map((event) => event.id), [
      second.id,
      original.id,
    ]);

    expect(await from.archive(original.id), isTrue);
    expect((await right.merge(await snapshot())).updated, 1);
    expect((await to.get(original.id))?.archived, isTrue);
    expect(await from.delete(original.id), isTrue);
    expect((await right.merge(await snapshot())).deleted, 1);
    expect(await to.get(original.id), isNull);
    expect((await right.merge(created)).added, 0);
    await to.seedSync();
    final replay = await right.createSnapshot(
      deviceId: 'other',
      deviceName: 'B',
    );
    final removed = replay.entities.singleWhere((e) => e.id == original.id);
    expect(removed.deleted, isTrue);
    expect(removed.payload, isNull);
  }, skip: !Platform.isWindows);

  test('two isolated R2 clients use HTTP for sync and remote backup', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final dirs = <String>{'/'};
    final files = <String, String>{};
    final methods = <String>{};
    final accesses = <String>[];
    final subscription = server.listen((req) async {
      final path = req.uri.path == '/'
          ? '/'
          : req.uri.path.replaceFirst(RegExp(r'/$'), '');
      final body = await utf8.decoder.bind(req).join();
      methods.add(req.method);
      accesses.add(path);
      String parent(String value) =>
          value.substring(0, value.lastIndexOf('/')).isEmpty
          ? '/'
          : value.substring(0, value.lastIndexOf('/'));
      switch (req.method) {
        case 'MKCOL':
          req.response.statusCode = dirs.contains(path)
              ? 405
              : dirs.contains(parent(path))
              ? (dirs.add(path) ? 201 : 405)
              : 409;
        case 'PUT':
          if (!dirs.contains(parent(path))) {
            req.response.statusCode = 409;
          } else {
            files[path] = body;
            req.response.statusCode = 201;
          }
        case 'MOVE':
          final target = Uri.parse(req.headers.value('Destination')!).path;
          final content = files.remove(path);
          if (content == null) {
            req.response.statusCode = 404;
          } else {
            files[target] = content;
            req.response.statusCode = 201;
          }
        case 'GET':
          final content = files[path];
          req.response.statusCode = content == null ? 404 : 200;
          if (content != null) req.response.write(content);
        case 'PROPFIND':
          if (!dirs.contains(path)) {
            req.response.statusCode = 404;
          } else {
            String xml(String entry) {
              final name = entry == '/' ? '' : entry.split('/').last;
              final href = dirs.contains(entry) && entry != '/'
                  ? '$entry/'
                  : entry;
              final type = dirs.contains(entry) ? '<D:collection/>' : '';
              return '<D:response><D:href>$href</D:href><D:propstat><D:prop>'
                  '<D:displayname>$name</D:displayname><D:resourcetype>$type'
                  '</D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status>'
                  '</D:propstat></D:response>';
            }

            req.response.statusCode = 207;
            req.response.write('<D:multistatus xmlns:D="DAV:">${xml(path)}');
            for (final entry in [...dirs, ...files.keys]) {
              if (entry != '/' && parent(entry) == path)
                req.response.write(xml(entry));
            }
            req.response.write('</D:multistatus>');
          }
        default:
          req.response.statusCode = 405;
      }
      await req.response.close();
    });
    addTearDown(() async {
      await server.close(force: true);
      await subscription.cancel();
    });

    final root = await Directory.systemTemp.createTemp('r2-dav-pair-');
    addTearDown(() => root.delete(recursive: true));
    Future<(WebDavSyncService, R2DateEventRepository)> device(String id) async {
      final db = await FocusFlowDatabase.open(path: '${root.path}/$id.db');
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
      );
      addTearDown(app.dispose);
      app.attachSyncStore(
        SyncStore(
          database: db,
          tasks: tasks,
          plans: plans,
          notes: notes,
          groups: groups,
          sessions: sessions,
          wireVersion: 2,
        ),
      );
      app.attachBackupService(
        BackupService(
          database: db,
          tasks: tasks,
          plans: plans,
          notes: notes,
          groups: groups,
          sessions: sessions,
          timerStore: SqliteTimerStateStore(db),
          r2: true,
        ),
      );
      final dav = WebDavSyncService(
        state: app,
        configStore: _LocalDavConfig(
          WebDavConfig(
            deviceId: id,
            deviceName: id,
            serverUrl: 'http://127.0.0.1:${server.port}/',
            username: 'fixture',
            allowInsecureHttp: true,
          ),
        ),
        transportFactory: (config, password) =>
            HttpOverrides.runWithHttpOverrides(
              () => createHttpWebDavTransport(config, password, isolated: true),
              _RealLoopbackHttp(),
            ),
        prefs: prefs,
      );
      return (dav, R2DateEventRepository(db.db, syncV2: true));
    }

    final (a, datesA) = await device('fixture-a');
    final (b, datesB) = await device('fixture-b');
    const id = 'r2-do-not-leak-to-v1';
    await datesA.create(
      R2DateEvent(
        id: id,
        title: 'Fixture',
        originalDay: R2CivilDate(2027, 5, 1),
        kind: R2DateEventKind.countdown,
      ),
    );
    await a.sync();
    await expectLater(b.sync(), throwsA(isA<FirstSyncRequired>()));
    expect(await datesB.get(id), isNull);
    expect((await b.sync(allowFirstMerge: true)).added, 1);
    expect((await datesB.get(id))?.title, 'Fixture');
    expect(await datesB.archive(id), isTrue);
    await b.sync();
    expect((await a.sync()).updated, 1);
    expect((await datesA.get(id))?.archived, isTrue);
    await a.uploadRemoteBackup();
    final entry = (await b.remoteBackups()).single;
    final document = await b.downloadRemoteBackup(entry);
    expect(document.dateEvents.single.id, id);
    expect(document.dateEvents.single.archived, isTrue);

    R2DateEvent edited(String title) => R2DateEvent(
      id: id,
      title: title,
      originalDay: R2CivilDate(2027, 5, 1),
      kind: R2DateEventKind.countdown,
      archived: true,
    );
    await datesA.update(edited('A edit'));
    await datesB.update(edited('B edit'));
    expect((await b.sync()).conflicts, 0);
    expect((await a.sync()).conflicts, 1);
    expect((await a.sync()).conflicts, 1);
    final conflict = (await a.state.syncConflicts()).single['id'] as String;
    await datesA.update(edited('A newer edit'));
    await expectLater(
      a.state.resolveSyncConflict(conflict, useRemote: true),
      throwsStateError,
    );
    expect((await datesA.get(id))?.title, 'A newer edit');
    await a.state.resolveSyncConflict(conflict, useRemote: false);
    expect(await a.state.syncConflicts(), isEmpty);
    await a.sync();
    expect((await b.sync()).updated, 1);
    expect((await datesB.get(id))?.title, 'A newer edit');
    expect((await a.sync()).conflicts, 0);
    expect(await a.state.syncConflicts(), isEmpty);

    expect(await datesA.delete(id), isTrue);
    await a.sync();
    expect((await b.sync()).deleted, 1);
    expect(await datesB.get(id), isNull);
    expect(
      accesses.every(
        (path) => path == '/FocusFlow' || path.startsWith('/FocusFlow/r2-v2'),
      ),
      isTrue,
    );
    expect(methods, containsAll(['MKCOL', 'PROPFIND', 'PUT', 'MOVE', 'GET']));
    expect(files.keys.any((path) => path.contains('.tmp-')), isFalse);
  }, skip: !Platform.isWindows);
}
