import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/sqlite_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_note_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_timer_group_repository.dart';
import 'package:focus_flow/data/sync/sync_change_log.dart';
import 'package:focus_flow/data/sync/sync_snapshot.dart';
import 'package:focus_flow/data/sync/sync_store.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late FocusFlowDatabase dbA;
  late FocusFlowDatabase dbB;
  late SyncStore a;
  late SyncStore b;
  final List<Directory> tempDirs = <Directory>[];

  Future<SyncStore> open(String device) async {
    final Directory dir = await Directory.systemTemp.createTemp('focus_sync_test_');
    tempDirs.add(dir);
    final FocusFlowDatabase db = await FocusFlowDatabase.open(
      factory: databaseFactoryFfi,
      path: '${dir.path}/test.db',
    );
    final SqliteTaskRepository tasks = await SqliteTaskRepository.load(db);
    final SqlitePlanRepository plans = await SqlitePlanRepository.load(db);
    final SqliteNoteRepository notes = await SqliteNoteRepository.load(db);
    final SqliteTimerGroupRepository groups = await SqliteTimerGroupRepository.load(db);
    final SqliteFocusSessionRepository sessions = await SqliteFocusSessionRepository.load(db);
    final SyncStore store = SyncStore(
      database: db,
      tasks: tasks,
      plans: plans,
      notes: notes,
      groups: groups,
      sessions: sessions,
    );
    await store.bootstrap();
    SyncChangeLog.deviceId = device;
    return store;
  }

  Future<void> flush(SyncStore store) async {
    await store.tasks.flush();
    await store.plans.flush();
    await store.notes.flush();
    await store.groups.flush();
    await store.sessions.flush();
  }

  setUp(() async {
    a = await open('device_a');
    b = await open('device_b');
    dbA = a.database;
    dbB = b.database;
  });

  tearDown(() async {
    await dbA.close();
    await dbB.close();
    for (final Directory dir in tempDirs) {
      await dir.delete(recursive: true);
    }
    tempDirs.clear();
  });

  test('本地业务写入与同步队列同事务，快照包含实体版本', () async {
    SyncChangeLog.deviceId = 'device_a';
    a.tasks.insert(TaskItem(id: 't1', title: '读书', createdAt: DateTime(2026, 12, 2)));
    await flush(a);
    final rows = await dbA.db.query('sync_entities');
    expect(rows, hasLength(1));
    expect(rows.single['rev'], 1);
    expect(rows.single['payload'], contains('读书'));
    final snapshot = await a.createSnapshot(deviceId: 'device_a', deviceName: '手机');
    expect(snapshot.entities.single.id, 't1');
    expect(snapshot.sequence, 1);
  });

  test('两台设备新增数据双向合并，重复同步不重复', () async {
    SyncChangeLog.deviceId = 'device_a';
    a.tasks.insert(TaskItem(id: 't1', title: '读书', createdAt: DateTime(2026, 12, 2)));
    await flush(a);
    SyncChangeLog.deviceId = 'device_b';
    b.plans.insert(PlanEntry(id: 'p1', title: '开会', at: DateTime(2026, 12, 3, 9), createdAt: DateTime(2026, 12, 2)));
    await flush(b);

    await b.merge(await a.createSnapshot(deviceId: 'device_a', deviceName: '手机'));
    await b.reloadAll();
    expect(b.tasks.readAll().map((e) => e.id), contains('t1'));
    await a.merge(await b.createSnapshot(deviceId: 'device_b', deviceName: '平板'));
    await a.reloadAll();
    expect(a.plans.readAll().map((e) => e.id), contains('p1'));

    final before = await dbA.countRows('tasks') + await dbA.countRows('plans');
    await a.merge(await b.createSnapshot(deviceId: 'device_b', deviceName: '平板'));
    await a.reloadAll();
    final after = await dbA.countRows('tasks') + await dbA.countRows('plans');
    expect(after, before);
  });

  test('同版本并发修改保留本机并记录冲突，可显式采用远端', () async {
    SyncChangeLog.deviceId = 'device_a';
    a.tasks.insert(TaskItem(id: 't1', title: '原版', createdAt: DateTime(2026, 12, 2)));
    await flush(a);
    await b.merge(await a.createSnapshot(deviceId: 'device_a', deviceName: '手机'));
    await b.reloadAll();

    SyncChangeLog.deviceId = 'device_a';
    a.tasks.update(TaskItem(id: 't1', title: '手机改了', createdAt: DateTime(2026, 12, 2)));
    await flush(a);
    SyncChangeLog.deviceId = 'device_b';
    b.tasks.update(TaskItem(id: 't1', title: '平板改了', createdAt: DateTime(2026, 12, 2)));
    await flush(b);

    final aMeta = await dbA.db.query('sync_entities');
    final bMeta = await dbB.db.query('sync_entities');
    expect(aMeta.single['rev'], 2, reason: 'A 版本 ${aMeta.single}');
    expect(bMeta.single['rev'], 2, reason: 'B 版本 ${bMeta.single}');
    final summary = await b.merge(await a.createSnapshot(deviceId: 'device_a', deviceName: '手机'));
    await b.reloadAll();
    expect(summary.conflicts, 1);
    expect(b.tasks.readAll().single.title, '平板改了');
    final conflicts = await b.openConflicts();
    expect(conflicts, hasLength(1));
    await b.resolveConflict(conflicts.single['id'] as String, useRemote: true);
    expect(b.tasks.readAll().single.title, '手机改了');
    expect(await b.openConflicts(), isEmpty);
  });

  test('删除以墓碑传播，且复活旧快照不会覆盖删除', () async {
    SyncChangeLog.deviceId = 'device_a';
    a.tasks.insert(TaskItem(id: 't1', title: '读书', createdAt: DateTime(2026, 12, 2)));
    await flush(a);
    final oldSnapshot = await a.createSnapshot(deviceId: 'device_a', deviceName: '手机');
    await b.merge(oldSnapshot);
    await b.reloadAll();

    SyncChangeLog.deviceId = 'device_a';
    expect(a.tasks.delete('t1'), isTrue);
    await flush(a);
    final deleted = await a.merge(await b.createSnapshot(deviceId: 'device_b', deviceName: '平板'));
    expect(deleted.deleted, 0);
    await b.merge(await a.createSnapshot(deviceId: 'device_a', deviceName: '手机'));
    await b.reloadAll();
    expect(b.tasks.readAll(), isEmpty);

    await b.merge(oldSnapshot);
    await b.reloadAll();
    expect(b.tasks.readAll(), isEmpty);
  });

  test('损坏快照在合并前拒绝，本地数据不变', () async {
    SyncChangeLog.deviceId = 'device_a';
    a.tasks.insert(TaskItem(id: 't1', title: '读书', createdAt: DateTime(2026, 12, 2)));
    await flush(a);
    final raw = (await a.createSnapshot(deviceId: 'device_a', deviceName: '手机')).encode();
    expect(raw, contains('focusflow.sync'));
    expect(() => SyncSnapshot.decode(raw.replaceFirst('"rev": 1', '"rev": 0')), throwsFormatException);
    expect(a.tasks.readAll(), hasLength(1));
  });
}
