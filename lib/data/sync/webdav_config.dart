import 'dart:convert';
import 'dart:io';

import '../../app/r2_preview_profile.dart';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../shared/utils/random_id.dart';

/// WebDAV 非敏感配置。密码只存在于 [WebDavCredentialStore] 的安全存储里。
class WebDavConfig {
  const WebDavConfig({
    required this.deviceId,
    required this.deviceName,
    this.serverUrl = '',
    this.username = '',
    this.directory = 'FocusFlow',
    this.autoSync = false,
    this.syncAppearance = false,
    this.allowInsecureHttp = false,
  });

  final String deviceId;
  final String deviceName;
  final String serverUrl;
  final String username;
  final String directory;
  final bool autoSync;
  final bool syncAppearance;
  final bool allowInsecureHttp;

  bool get isConfigured =>
      serverUrl.trim().isNotEmpty &&
      username.trim().isNotEmpty &&
      deviceId.isNotEmpty;

  WebDavConfig copyWith({
    String? deviceId,
    String? deviceName,
    String? serverUrl,
    String? username,
    String? directory,
    bool? autoSync,
    bool? syncAppearance,
    bool? allowInsecureHttp,
  }) => WebDavConfig(
    deviceId: deviceId ?? this.deviceId,
    deviceName: deviceName ?? this.deviceName,
    serverUrl: serverUrl ?? this.serverUrl,
    username: username ?? this.username,
    directory: directory ?? this.directory,
    autoSync: autoSync ?? this.autoSync,
    syncAppearance: syncAppearance ?? this.syncAppearance,
    allowInsecureHttp: allowInsecureHttp ?? this.allowInsecureHttp,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'deviceId': deviceId,
    'deviceName': deviceName,
    'serverUrl': serverUrl,
    'username': username,
    'directory': directory,
    'autoSync': autoSync,
    'syncAppearance': syncAppearance,
    'allowInsecureHttp': allowInsecureHttp,
  };
}

/// 配置持久化与密码安全存储。
class WebDavConfigStore {
  WebDavConfigStore({
    this.prefs,
    this.channel = const MethodChannel('focus_flow/secure'),
    this.isolated = false,
  });

  final SharedPreferences? prefs;
  final MethodChannel channel;
  final bool isolated;
  static String? _previewPassword;
  bool get _isolated =>
      isolated ||
      isAndroidR2Preview ||
      Platform.environment['FOCUSFLOW_TEST_MODE'] == '1';
  static const String _configKey = 'focus_flow.webdav.config';
  static const String _passwordKey = 'focus_flow.webdav.password';

  Future<WebDavConfig> load() async {
    final SharedPreferences store =
        prefs ?? await SharedPreferences.getInstance();
    final String? raw = store.getString(_configKey);
    final Map<String, Object?> saved = raw == null
        ? <String, Object?>{}
        : Map<String, Object?>.from(jsonDecode(raw) as Map);
    return WebDavConfig(
      deviceId: saved['deviceId'] as String? ?? randomId('device'),
      deviceName: saved['deviceName'] as String? ?? '我的设备',
      serverUrl: saved['serverUrl'] as String? ?? '',
      username: saved['username'] as String? ?? '',
      directory: saved['directory'] as String? ?? 'FocusFlow',
      autoSync: saved['autoSync'] as bool? ?? false,
      syncAppearance: saved['syncAppearance'] as bool? ?? false,
      allowInsecureHttp: saved['allowInsecureHttp'] as bool? ?? false,
    );
  }

  Future<void> save(WebDavConfig config) async {
    final SharedPreferences store =
        prefs ?? await SharedPreferences.getInstance();
    await store.setString(_configKey, jsonEncode(config.toJson()));
  }

  /// 清掉地址、账号与同步开关，只保留设备 ID 和设备名称。
  ///
  /// 设备 ID 是远端 devices/ 下的目录名，跟着这台设备走；
  /// 换掉它会让这台设备以前发布的快照变成「另一台设备」的数据，
  /// 用户重新配置后会被当成陌生设备再合并一次，所以这里保留。
  Future<WebDavConfig> clearCredentials() async {
    final WebDavConfig current = await load();
    final WebDavConfig cleared = WebDavConfig(
      deviceId: current.deviceId,
      deviceName: current.deviceName,
    );
    await save(cleared);
    return cleared;
  }

  Future<String?> password() async {
    if (_isolated) return _previewPassword;
    try {
      return await channel.invokeMethod<String>('get', <String, Object?>{
        'key': _passwordKey,
      });
    } catch (_) {
      return null;
    }
  }

  Future<bool> savePassword(String password) async {
    if (_isolated) {
      _previewPassword = password;
      return true;
    }
    try {
      return await channel.invokeMethod<bool>('put', <String, Object?>{
            'key': _passwordKey,
            'value': password,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearPassword() async {
    if (_isolated) {
      _previewPassword = null;
      return;
    }
    try {
      await channel.invokeMethod<void>('remove', <String, Object?>{
        'key': _passwordKey,
      });
    } catch (_) {
      // 本地数据仍可正常使用
    }
  }
}
