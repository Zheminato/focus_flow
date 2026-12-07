import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/sqlite_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_note_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_timer_group_repository.dart';
import 'package:focus_flow/data/sync/sync_change_log.dart';
import 'package:focus_flow/data/sync/sync_store.dart';
import 'package:focus_flow/data/sync/webdav_config.dart';
import 'package:focus_flow/data/sync/webdav_sync_service.dart';
import 'package:focus_flow/data/sync/webdav_transport.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _MemoryDav implements WebDavTransport {
  final Map<String, String> files = <String, String>{};
  final Set<String> dirs = <String>{'/FocusFlow', '/FocusFlow/backups', '/FocusFlow/devices'};

  @override
  Future<void> ensureDirectory(String path) async => dirs.add(path);

  @override
  Future<List<WebDavEntry>> list(String path) async {
    final String prefix = path.endsWith('/') ? path : '$path/';
    final Set<String> names = <String>{};
    for (final String key in <String>[...dirs, ...files.keys]) {
      if (!key.startsWith(prefix)) continue;
      final String rest = key.substring(prefix.length);
      if (rest.isEmpty) continue;
      names.add(rest.split('/').first);
    }
    return <WebDavEntry>[
      for (final String name in names)
        WebDavEntry(
          name: name,
          path: '$prefix$name',
          directory: dirs.contains('$prefix$name'),
          size: files['$prefix$name']?.length ?? 0,
        ),
    ];
  }

  @override
  Future<String> get(String path) async => files[path] ?? (throw const FormatException('404'));

  @override
  Future<void> put(String path, String content) async {
    final int slash = path.lastIndexOf('/');
    dirs.add(path.substring(0, slash));
    files[path] = content;
  }

  @override
  Future<void> delete(String path) async {
    files.remove(path);
    dirs.remove(path);
  }

  @override
  Future<void> testConnection() async {}

  @override
  Future<void> dispose() async {}
}

class _ConfigStore extends WebDavConfigStore {
  _ConfigStore(this.fixed, SharedPreferences? prefs) : super(prefs: prefs);
  final WebDavConfig fixed;
  @override
  Future<WebDavConfig> load() async => fixed;
  @override
  Future<String?> password() async => 'secret';
  @override
  Future<bool> savePassword(String password) async => true;
  @override
  Future<void> clearPassword() async {}
}

void main() {
  setUpAll(sqfliteFfiInit);
  late _MemoryDav server;
  final List<Directory> tempDirs = <Directory>[];
  final List<FocusFlowDatabase> databases = <FocusFlowDatabase>[];

  Future<({AppState state, SyncStore store, WebDavSyncService sync, FocusFlowDatabase db})> openDevice(
    String id,
    String name,
  ) async {
    final Directory dir = await Directory.systemTemp.createTemp('focus_dav_test_');
    tempDirs.add(dir);
    final FocusFlowDatabase db = await FocusFlowDatabase.open(
      factory: databaseFactoryFfi,
      path: '${dir.path}/test.db',
    );
    databases.add(db);
    final tasks = await SqliteTaskRepository.load(db);
    final plans = await SqlitePlanRepository.load(db);
    final notes = await SqliteNoteRepository.load(db);
    final groups = await SqliteTimerGroupRepository.load(db);
    final sessions = await SqliteFocusSessionRepository.load(db);
    final store = SyncStore(database: db, tasks: tasks, plans: plans, notes: notes, groups: groups, sessions: sessions);
    await store.bootstrap();
    final state = AppState.withRepositories(
      taskRepository: tasks,
      noteRepository: notes,
      planRepository: plans,
      timerGroupRepository: groups,
      sessionRepository: sessions,
      now: DateTime(2026, 12, 2, 9),
    )..attachSyncStore(store);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final _ConfigStore configs = _ConfigStore(
      WebDavConfig(
        deviceId: id,
        deviceName: name,
        serverUrl: 'https://example.test',
        username: 'user',
      ),
      prefs,
    );
    final sync = WebDavSyncService(
      state: state,
      configStore: configs,
      transportFactory: (WebDavConfig _, String _) async => server,
      prefs: prefs,
    );
    await sync.initialize();
    return (state: state, store: store, sync: sync, db: db);
  }

  setUp(() {
    server = _MemoryDav();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  tearDown(() async {
    for (final FocusFlowDatabase db in databases) {
      await db.close();
    }
    databases.clear();
    for (final Directory dir in tempDirs) {
      await dir.delete(recursive: true);
    }
    tempDirs.clear();
  });

  test('空远端首次同步上传本机快照', () async {
    final a = await openDevice('device_a', '手机');
    SyncChangeLog.deviceId = 'device_a';
    a.state.addTask(title: '读书');
    await a.store.tasks.flush();
    final summary = await a.sync.sync();
    expect(summary.conflicts, 0);
    expect(server.files.keys.where((String p) => p.contains('device_a/snapshots')), hasLength(1));
    expect(a.sync.lastSync, isNotNull);
    await a.db.close();
  });

  test('第二设备首次同步必须确认，合并后双方数据都在', () async {
    final a = await openDevice('device_a', '手机');
    SyncChangeLog.deviceId = 'device_a';
    a.state.addTask(title: '读书');
    await a.store.tasks.flush();
    await a.sync.sync();

    final b = await openDevice('device_b', '平板');
    SyncChangeLog.deviceId = 'device_b';
    b.state.addPlan(title: '开会', at: DateTime(2026, 12, 3, 9));
    await b.store.plans.flush();
    // 首次同步要把「远端有别的设备」这件事交给用户决定，不能算失败：
    // 状态卡显示的应该是「未同步」，对话框里给的也得是设备名而不是目录 ID。
    Object? caught;
    try {
      await b.sync.sync();
    } catch (error) {
      caught = error;
    }
    expect(caught, isA<FirstSyncRequired>());
    expect((caught! as FirstSyncRequired).remoteDevices, contains('手机'));
    expect(b.sync.runState, SyncRunState.idle);
    expect(b.sync.failure, isNull);
    final summary = await b.sync.sync(allowFirstMerge: true);
    expect(summary.added, greaterThanOrEqualTo(1));
    expect(b.state.tasks.map((e) => e.title), contains('读书'));
    await a.sync.sync();
    expect(a.state.plansOn(DateTime(2026, 12, 3)).map((e) => e.title), contains('开会'));
    await a.db.close();
    await b.db.close();
  });

  test('删除通过快照传播，重复同步不产生重复历史', () async {
    final a = await openDevice('device_a', '手机');
    SyncChangeLog.deviceId = 'device_a';
    a.state.addTask(title: '读书');
    await a.store.tasks.flush();
    await a.sync.sync();
    final b = await openDevice('device_b', '平板');
    await b.sync.sync(allowFirstMerge: true);
    expect(b.state.tasks, hasLength(1));
    SyncChangeLog.deviceId = 'device_a';
    a.state.deleteTask(a.state.tasks.single.id);
    await a.store.tasks.flush();
    await a.sync.sync();
    await b.sync.sync();
    expect(b.state.tasks, isEmpty);
    await b.sync.sync();
    expect(b.state.tasks, isEmpty);
    await a.db.close();
    await b.db.close();
  });
}
