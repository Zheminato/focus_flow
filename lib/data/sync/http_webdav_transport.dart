import 'dart:convert';
import 'dart:io';

import '../../app/r2_preview_profile.dart';

import 'webdav_client.dart';
import 'webdav_config.dart';
import 'webdav_transport.dart';

/// 把纯 Dart WebDavClient 适配成同步服务依赖的窄接口。
class HttpWebDavTransport implements WebDavTransport {
  HttpWebDavTransport(this._client);

  final WebDavClient _client;

  String _relative(String path) {
    final String base = _client.baseUri.path;
    if (base.isEmpty || base == '/') return path;
    final String normalized = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    return path.startsWith(normalized)
        ? path.substring(normalized.length)
        : path;
  }

  @override
  Future<void> testConnection() async {
    await _client.testConnection();
  }

  @override
  Future<void> ensureDirectory(String path) => _client.ensureDirectory(path);

  @override
  Future<List<WebDavEntry>> list(String path) async {
    final resources = await _client.list(path);
    return <WebDavEntry>[
      for (final WebDavResource resource in resources)
        WebDavEntry(
          name: resource.displayName?.isNotEmpty == true
              ? resource.displayName!
              : resource.path.split('/').last,
          path: _relative(resource.path),
          directory: resource.isCollection,
          size: resource.contentLength ?? 0,
          modifiedAt: resource.lastModified,
        ),
    ];
  }

  @override
  Future<String> get(String path) async => utf8.decode(await _client.get(path));

  @override
  Future<void> put(String path, String content) =>
      _client.put(path, utf8.encode(content), atomic: true);

  @override
  Future<void> delete(String path) => _client.delete(path);

  @override
  Future<void> dispose() async {
    _client.dispose();
  }
}

Future<WebDavTransport> createHttpWebDavTransport(
  WebDavConfig config,
  String password, {
  bool isolated = false,
}) async {
  final Uri? uri = Uri.tryParse(config.serverUrl.trim());
  if (uri == null || uri.host.isEmpty) {
    throw const FormatException('WebDAV 地址无效');
  }
  final preview =
      isolated ||
      isAndroidR2Preview ||
      Platform.environment['FOCUSFLOW_TEST_MODE'] == '1';
  if (preview &&
      (uri.host != '127.0.0.1' && uri.host != '::1' ||
          uri.userInfo.isNotEmpty)) {
    throw const FormatException('隔离预览的 WebDAV 只允许本机测试地址 127.0.0.1 或 ::1。');
  }
  final HttpClient? direct = preview
      ? (HttpClient()..findProxy = (_) => 'DIRECT')
      : null;
  return HttpWebDavTransport(
    WebDavClient(
      baseUri: uri,
      httpClient: direct,
      username: config.username,
      password: password,
      deviceId: config.deviceId,
      allowInsecureHttp: config.allowInsecureHttp,
    ),
  );
}
