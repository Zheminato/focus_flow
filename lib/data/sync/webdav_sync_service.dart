import 'package:shared_preferences/shared_preferences.dart';

import '../../app/state/app_state.dart';
import '../backup/backup_format.dart';
import 'sync_snapshot.dart';
import 'sync_store.dart';
import 'webdav_config.dart';
import 'webdav_transport.dart';

enum SyncRunState { idle, running, success, failed }

class FirstSyncRequired implements Exception {
  const FirstSyncRequired(this.remoteDevices);
  final List<String> remoteDevices;
}

class WebDavSyncService {
  WebDavSyncService({
    required this.state,
    required this.configStore,
    required this.transportFactory,
    this.prefs,
    this.captureAppearance = _emptyPreferences,
    this.applyAppearance,
  });

  final AppState state;
  final WebDavConfigStore configStore;
  final Future<WebDavTransport> Function(WebDavConfig, String) transportFactory;
  final SharedPreferences? prefs;
  final Future<Map<String, Object?>> Function() captureAppearance;
  final void Function(Map<String, Object?>)? applyAppearance;

  static Future<Map<String, Object?>> _emptyPreferences() async =>
      const <String, Object?>{};

  static const String _lastSyncPrefix = 'focus_flow.sync.last.';
  static const String _initializedPrefix = 'focus_flow.sync.initialized.';
  bool _running = false;

  /// 上次同步时间的存储键：设置页只需要读这一条，不为此新建一个服务实例。
  static String lastSyncKey(String deviceId, {int wireVersion = 1}) =>
      wireVersion == 2
      ? '${_lastSyncPrefix}r2.$deviceId'
      : '$_lastSyncPrefix$deviceId';

  int get wireVersion => state.syncWireVersion;
  String _initializedKey(String deviceId) => wireVersion == 2
      ? '${_initializedPrefix}r2.$deviceId'
      : '$_initializedPrefix$deviceId';

  /// 读取某台设备上一次成功同步的时间（本地时区，没同步过返回 null）。
  static Future<DateTime?> readLastSync(
    WebDavConfig config, {
    SharedPreferences? prefs,
    int wireVersion = 1,
  }) async {
    final SharedPreferences store =
        prefs ?? await SharedPreferences.getInstance();
    final String? raw = store.getString(
      lastSyncKey(config.deviceId, wireVersion: wireVersion),
    );
    return raw == null ? null : DateTime.tryParse(raw)?.toLocal();
  }

  bool get isRunning => _running;
  SyncRunState runState = SyncRunState.idle;
  String? failure;
  DateTime? lastSync;

  Future<SharedPreferences> _prefsInstance() async =>
      prefs ?? await SharedPreferences.getInstance();

  Future<void> initialize() async {
    final config = await configStore.load();
    lastSync = await readLastSync(
      config,
      prefs: await _prefsInstance(),
      wireVersion: wireVersion,
    );
  }

  String _message(Object error) {
    final String text = error.toString();
    if (text.contains('401') || text.toLowerCase().contains('unauth'))
      return 'auth';
    if (text.contains('404') || text.toLowerCase().contains('notfound'))
      return 'notFound';
    if (text.toLowerCase().contains('socket') ||
        text.toLowerCase().contains('connection'))
      return 'network';
    if (text.contains('FormatException') || text.contains('BackupException'))
      return 'invalid';
    return 'generic';
  }

  Future<WebDavTransport> _client(WebDavConfig config) async {
    final String? password = await configStore.password();
    if (password == null || password.isEmpty) {
      throw const FormatException('WebDAV password required');
    }
    return transportFactory(config, password);
  }

  String _root(WebDavConfig config) {
    String value = config.directory.trim();
    if (value.isEmpty) value = 'FocusFlow';
    if (!value.startsWith('/')) value = '/$value';
    if (value.endsWith('/')) value = value.substring(0, value.length - 1);
    return wireVersion == 2 ? '$value/r2-v2' : value;
  }

  String _join(String root, String child) => '$root/$child';

  Future<void> _ensureLayout(
    WebDavTransport client,
    WebDavConfig config,
  ) async {
    final String root = _root(config);
    if (wireVersion == 2) {
      // MKCOL does not create missing ancestors. Provision the collection
      // only; do not read or alter any legacy snapshots underneath it.
      final parts = root.split('/').where((part) => part.isNotEmpty).toList();
      var ancestor = '';
      for (var index = 0; index < parts.length - 1; index++) {
        ancestor += '/${parts[index]}';
        await client.ensureDirectory(ancestor);
      }
    }
    await client.ensureDirectory(root);
    await client.ensureDirectory(_join(root, 'backups'));
    await client.ensureDirectory(_join(root, 'devices'));
  }

  Future<void> testConnection() async {
    final config = await configStore.load();
    final client = await _client(config);
    try {
      await _ensureLayout(client, config);
      await client.testConnection();
    } finally {
      await client.dispose();
    }
  }

  Future<List<WebDavEntry>> remoteBackups() async {
    final config = await configStore.load();
    final client = await _client(config);
    try {
      final String path = _join(_root(config), 'backups');
      await client.ensureDirectory(path);
      final entries = await client.list(path);
      return entries
          .where(
            (WebDavEntry e) =>
                !e.directory && e.name.endsWith('.focusflow.json'),
          )
          .toList()
        ..sort((WebDavEntry a, WebDavEntry b) => b.name.compareTo(a.name));
    } finally {
      await client.dispose();
    }
  }

  Future<void> uploadRemoteBackup({
    Map<String, Object?>? activeTimer,
    Map<String, Object?> preferences = const <String, Object?>{},
  }) async {
    final config = await configStore.load();
    final client = await _client(config);
    try {
      await _ensureLayout(client, config);
      final document = await state.buildBackup(
        activeTimer: activeTimer,
        preferences: preferences,
      );
      final String safeDevice = config.deviceName.replaceAll(
        RegExp(r'[^A-Za-z0-9_\-\u4e00-\u9fff]'),
        '_',
      );
      final DateTime now = document.exportedAt;
      final String stamp =
          '${now.year}-${_two(now.month)}-${_two(now.day)}_'
          '${_two(now.hour)}${_two(now.minute)}${_two(now.second)}';
      final String name =
          'FocusFlow_Backup_${stamp}_$safeDevice.focusflow.json';
      await client.put(
        _join(_join(_root(config), 'backups'), name),
        BackupCodec.encode(document),
      );
    } finally {
      await client.dispose();
    }
  }

  Future<BackupDocument> downloadRemoteBackup(WebDavEntry entry) async {
    final config = await configStore.load();
    final client = await _client(config);
    try {
      return BackupCodec.decode(
        await client.get(entry.path),
        allowR2: state.r2BackupAvailable,
      );
    } finally {
      await client.dispose();
    }
  }

  Future<void> deleteRemoteBackup(WebDavEntry entry) async {
    final config = await configStore.load();
    final client = await _client(config);
    try {
      await client.delete(entry.path);
    } finally {
      await client.dispose();
    }
  }

  Future<List<String>> remoteDeviceNames(
    WebDavTransport client,
    WebDavConfig config,
  ) async {
    final String path = _join(_root(config), 'devices');
    await client.ensureDirectory(path);
    final entries = await client.list(path);
    return entries
        .where((WebDavEntry e) => e.directory && e.name != config.deviceId)
        .map((WebDavEntry e) => e.name)
        .toList();
  }

  Future<SyncSnapshot?> _latestSnapshot(
    WebDavTransport client,
    String root,
    String deviceId,
  ) async {
    final String path = _join(
      _join(_join(root, 'devices'), deviceId),
      'snapshots',
    );
    final List<WebDavEntry> entries = await client.list(path);
    final files =
        entries
            .where(
              (WebDavEntry e) =>
                  !e.directory && e.name.endsWith('.focusflow.sync.json'),
            )
            .toList()
          ..sort((WebDavEntry a, WebDavEntry b) => b.name.compareTo(a.name));
    if (files.isEmpty) return null;
    return SyncSnapshot.decode(
      await client.get(files.first.path),
      expectedWireVersion: wireVersion,
    );
  }

  Future<void> uploadCurrentData() async {
    if (_running) throw StateError('同步正在运行');
    _running = true;
    WebDavTransport? client;
    try {
      final WebDavConfig config = await configStore.load();
      client = await _client(config);
      await _ensureLayout(client, config);
      await _publishSnapshot(client, config);
      final prefs = await _prefsInstance();
      await prefs.setBool(_initializedKey(config.deviceId), true);
      runState = SyncRunState.success;
    } catch (error) {
      runState = SyncRunState.failed;
      failure = _message(error);
      rethrow;
    } finally {
      await client?.dispose();
      _running = false;
    }
  }

  Future<void> _publishSnapshot(
    WebDavTransport client,
    WebDavConfig config,
  ) async {
    final snapshot = await state.buildSyncSnapshot(
      deviceId: config.deviceId,
      deviceName: config.deviceName,
      preferences: config.syncAppearance
          ? await captureAppearance()
          : const <String, Object?>{},
    );
    final String root = _root(config);
    final String deviceDir = _join(_join(root, 'devices'), config.deviceId);
    final String dir = _join(deviceDir, 'snapshots');
    await client.ensureDirectory(deviceDir);
    await client.ensureDirectory(dir);
    final String name =
        '${snapshot.sequence.toString().padLeft(8, '0')}_'
        '${snapshot.exportedAt.millisecondsSinceEpoch}.focusflow.sync.json';
    await client.put(_join(dir, name), snapshot.encode());
  }

  Future<SyncSummary> sync({bool allowFirstMerge = false}) async {
    if (_running) throw StateError('同步正在运行');
    _running = true;
    runState = SyncRunState.running;
    failure = null;
    final WebDavConfig config = await configStore.load();
    if (!config.isConfigured) {
      _running = false;
      runState = SyncRunState.failed;
      failure = 'notConfigured';
      throw const FormatException('WebDAV not configured');
    }
    WebDavTransport? client;
    try {
      final prefs = await _prefsInstance();
      final String initializedKey = _initializedKey(config.deviceId);
      final bool initialized = prefs.getBool(initializedKey) ?? false;
      client = await _client(config);
      await _ensureLayout(client, config);
      final String root = _root(config);
      final List<String> others = await remoteDeviceNames(client, config);
      if (!initialized && others.isNotEmpty && !allowFirstMerge) {
        // 对话框里要给用户看设备名，不是 device_<uuid> 目录名。
        // 名字存在各设备最新快照的 deviceName 里，读不到才退回 ID。
        final List<String> labels = <String>[];
        for (final String deviceId in others) {
          final SyncSnapshot? remote = await _latestSnapshot(
            client,
            root,
            deviceId,
          );
          labels.add(
            remote?.deviceName.isNotEmpty == true
                ? remote!.deviceName
                : deviceId,
          );
        }
        throw FirstSyncRequired(labels);
      }

      int added = 0;
      int updated = 0;
      int deleted = 0;
      int conflicts = 0;
      for (final String deviceId in others) {
        final SyncSnapshot? remote = await _latestSnapshot(
          client,
          root,
          deviceId,
        );
        if (remote == null) continue;
        if (remote.deviceId != deviceId) {
          throw const FormatException('快照设备 ID 与目录不一致');
        }
        final summary = await state.mergeSyncSnapshot(remote);
        if (config.syncAppearance && remote.preferences.isNotEmpty) {
          applyAppearance?.call(remote.preferences);
        }
        added += summary.added;
        updated += summary.updated;
        deleted += summary.deleted;
        conflicts += summary.conflicts;
      }

      await _publishSnapshot(client, config);
      await prefs.setBool(initializedKey, true);
      lastSync = DateTime.now();
      await prefs.setString(
        lastSyncKey(config.deviceId, wireVersion: wireVersion),
        lastSync!.toUtc().toIso8601String(),
      );
      runState = SyncRunState.success;
      return SyncSummary(
        added: added,
        updated: updated,
        deleted: deleted,
        conflicts: conflicts,
      );
    } on FirstSyncRequired {
      // 首次同步等用户选「合并还是先上传」：这不是失败，
      // 状态卡不该刷成「同步失败 · 操作失败，请稍后重试」。
      runState = SyncRunState.idle;
      failure = null;
      rethrow;
    } catch (error) {
      runState = SyncRunState.failed;
      failure = _message(error);
      rethrow;
    } finally {
      await client?.dispose();
      _running = false;
    }
  }

  Future<void> resetConfig() async {
    final config = await configStore.load();
    await configStore.clearPassword();
    final prefs = await _prefsInstance();
    await prefs.remove(_initializedKey(config.deviceId));
    await prefs.remove(lastSyncKey(config.deviceId, wireVersion: wireVersion));
    lastSync = null;
  }
}

String _two(int value) => value.toString().padLeft(2, '0');
