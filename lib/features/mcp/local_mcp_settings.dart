import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'local_task_mcp.dart';

/// Only the app UI can configure this service. The preference sits beside
/// the native token and never enters the planner database, backups or sync.
enum LocalMcpStatus {
  off,
  starting,
  running,
  credentialUnavailable,
  listenerUnavailable,
  preferenceUnavailable,
}

abstract interface class LocalMcpSettingsStore {
  Future<bool?> readPreference();
  Future<void> savePreference(bool value);
  Future<String> prepareCredential({required bool generate});
  Future<void> releaseCredential();
}

final class WindowsMcpSettingsStore implements LocalMcpSettingsStore {
  const WindowsMcpSettingsStore();

  static const MethodChannel _channel = MethodChannel(
    'focus_flow/mcp_settings',
  );

  @override
  Future<bool?> readPreference() =>
      _channel.invokeMethod<bool>('readPreference');

  @override
  Future<void> savePreference(bool value) =>
      _channel.invokeMethod<void>('savePreference', value);

  @override
  Future<String> prepareCredential({required bool generate}) async {
    final token = await _channel.invokeMethod<String>(
      'prepareCredential',
      generate,
    );
    if (token == null || !RegExp(r'^[a-f0-9]{64}$').hasMatch(token)) {
      throw const FormatException('Invalid local MCP credential');
    }
    return token;
  }

  @override
  Future<void> releaseCredential() =>
      _channel.invokeMethod<void>('releaseCredential');
}

typedef McpStartListening = Future<Future<void> Function()> Function(
  String token,
);

final class LocalMcpSettingsController extends ChangeNotifier {
  LocalMcpSettingsController(this._store, this._startListening);

  final LocalMcpSettingsStore _store;
  final McpStartListening _startListening;
  Future<void> Function()? _close;
  bool _busy = false;
  bool _enabled = false;
  bool _legacyThisRun = false;
  bool _preferenceInvalid = false;
  bool _initialized = false;
  LocalMcpStatus _status = LocalMcpStatus.off;

  bool get busy => _busy;
  bool get enabled => _enabled;
  bool get listening => _close != null;
  bool get usingLegacyShortcut => _legacyThisRun;
  LocalMcpStatus get status => _status;

  static const address =
      'http://127.0.0.1:${LocalTaskMcp.port}${LocalTaskMcp.path}';

  static String? get credentialPath {
    final path = Platform.environment['FOCUSFLOW_DATA_DIR'];
    return path == null || path.isEmpty ? null : '$path\\mcp\\token';
  }

  Future<void> initialize({required bool legacyShortcut}) async {
    if (_initialized) return;
    _initialized = true;
    _busy = true;
    try {
      final bool? saved;
      try {
        saved = await _store.readPreference();
      } catch (_) {
        _preferenceInvalid = true;
        _status = LocalMcpStatus.preferenceUnavailable;
        return;
      }
      // Explicit off wins over the old launch flag.
      _legacyThisRun = saved == null && legacyShortcut;
      _enabled = saved ?? legacyShortcut;
      if (_enabled) await _listen(generate: false);
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> setEnabled(bool value) async {
    if (_busy) return;
    _busy = true;
    notifyListeners();
    try {
      if (value) {
        // Persist before binding so a port failure can be retried. Only an
        // explicit action may provision a missing credential.
        try {
          await _store.savePreference(true);
          _preferenceInvalid = false;
        } catch (_) {
          _preferenceInvalid = true;
          _status = LocalMcpStatus.preferenceUnavailable;
          return;
        }
        _enabled = true;
        _legacyThisRun = false;
        if (!listening) await _listen(generate: true);
      } else {
        final close = _close;
        if (close != null) {
          // Revoke access first, even if persistence subsequently fails.
          await close();
          _close = null;
        }
        await _releaseCredential();
        try {
          await _store.savePreference(false);
          _preferenceInvalid = false;
          _enabled = false;
          _legacyThisRun = false;
          _status = LocalMcpStatus.off;
        } catch (_) {
          _preferenceInvalid = true;
          _status = LocalMcpStatus.preferenceUnavailable;
        }
      }
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> retry() async {
    if (!_enabled || listening || _preferenceInvalid) return;
    await setEnabled(true);
  }

  Future<void> _listen({required bool generate}) async {
    _status = LocalMcpStatus.starting;
    notifyListeners();
    final String token;
    try {
      token = await _store.prepareCredential(generate: generate);
    } catch (_) {
      _status = LocalMcpStatus.credentialUnavailable;
      await _releaseCredential();
      return;
    }
    try {
      _close = await _startListening(token);
      _status = LocalMcpStatus.running;
    } catch (_) {
      // Never forward exception text or credentials to the UI or debug logs.
      _status = LocalMcpStatus.listenerUnavailable;
      await _releaseCredential();
    }
  }

  Future<void> _releaseCredential() async {
    try {
      await _store.releaseCredential();
    } catch (_) {
      // Failure to release a native hold cannot re-enable a closed listener.
    }
  }
}

final class LocalMcpScope
    extends InheritedNotifier<LocalMcpSettingsController> {
  const LocalMcpScope({
    required LocalMcpSettingsController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static LocalMcpSettingsController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LocalMcpScope>()?.notifier;
}
