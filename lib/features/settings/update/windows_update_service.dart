import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

const _ownerRepo = 'Zheminato/focus_flow';
const _assetLimit = 256 * 1024 * 1024;
const _idle = Duration(seconds: 20);

typedef WindowsVersion = (int, int, int);

WindowsVersion? parseWindowsVersion(String text) {
  final match = RegExp(
    r'^(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})$',
  ).firstMatch(text);
  if (match == null || match.end != text.length) return null;
  return (int.parse(match[1]!), int.parse(match[2]!), int.parse(match[3]!));
}

int _compare(WindowsVersion a, WindowsVersion b) {
  final major = a.$1.compareTo(b.$1);
  if (major != 0) return major;
  final minor = a.$2.compareTo(b.$2);
  return minor != 0 ? minor : a.$3.compareTo(b.$3);
}

enum WindowsPackageKind {
  setup('Setup.exe'),
  portable('Portable.zip');

  const WindowsPackageKind(this.suffix);
  final String suffix;

  static Future<WindowsPackageKind> detect() async {
    final folder = File(Platform.resolvedExecutable).parent.path;
    final flag = File('$folder${Platform.pathSeparator}portable.flag');
    return await flag.exists() ? portable : setup;
  }
}

class WindowsUpdateException implements Exception {
  const WindowsUpdateException(this.message);
  final String message;
}

class WindowsUpdate {
  const WindowsUpdate._(
    this.version,
    this.name,
    this.url,
    this.size,
    this.hash,
  );

  final String version;
  final String name;
  final Uri url;
  final int size;
  final String hash;
}

bool isWindowsAssetRedirectAllowed(Uri uri) =>
    uri.scheme == 'https' &&
    uri.userInfo.isEmpty &&
    uri.port == 443 &&
    !uri.hasFragment &&
    (uri.host == 'release-assets.githubusercontent.com' ||
        uri.host == 'objects.githubusercontent.com');

/// Considers only official Windows stable tags, not GitHub's default Latest.
WindowsUpdate? selectWindowsUpdate(
  List<dynamic> releases,
  String installed,
  WindowsPackageKind package,
) {
  final current = parseWindowsVersion(installed);
  if (current == null) {
    throw const WindowsUpdateException('无法识别当前 Windows 版本。');
  }
  Map<String, dynamic>? selected;
  var version = current;
  for (final release in releases) {
    if (release is! Map<String, dynamic> ||
        release['draft'] != false ||
        release['prerelease'] != false) {
      continue;
    }
    final tag = release['tag_name'];
    if (tag is! String || !tag.startsWith('windows-v')) continue;
    final candidate = parseWindowsVersion(tag.substring('windows-v'.length));
    if (candidate != null && _compare(candidate, version) > 0) {
      selected = release;
      version = candidate;
    }
  }
  if (selected == null) return null;
  final label = '${version.$1}.${version.$2}.${version.$3}';
  final name = 'FocusFlow-$label-Windows-x64-${package.suffix}';
  final expected = Uri.https(
    'github.com',
    '/$_ownerRepo/releases/download/windows-v$label/$name',
  );
  final assets = selected['assets'];
  if (assets is! List<dynamic>) {
    throw const WindowsUpdateException('Windows 发行信息未包含可验证的文件。');
  }
  final matching = assets
      .whereType<Map<String, dynamic>>()
      .where((item) => item['name'] == name)
      .toList(growable: false);
  if (matching.length != 1) {
    throw const WindowsUpdateException('没有找到唯一匹配当前版本类型的文件。');
  }
  final asset = matching.single;
  final size = asset['size'];
  final digest = asset['digest'];
  if (asset['state'] != 'uploaded' ||
      asset['browser_download_url'] != expected.toString() ||
      size is! int ||
      size < 1 ||
      size > _assetLimit ||
      digest is! String ||
      digest.length != 71 ||
      !RegExp(r'^sha256:[0-9a-fA-F]{64}$').hasMatch(digest)) {
    throw const WindowsUpdateException('发行文件地址、大小或 SHA-256 不符合要求。');
  }
  return WindowsUpdate._(
    label,
    name,
    expected,
    size,
    digest.substring(7).toLowerCase(),
  );
}

class WindowsUpdateService {
  const WindowsUpdateService({this.makeClient = HttpClient.new});

  final HttpClient Function() makeClient;

  Future<T> _network<T>(
    Duration limit,
    Future<T> Function(HttpClient client) operation,
  ) async {
    final client = makeClient()
      ..connectionTimeout = _idle
      ..autoUncompress = false;
    final deadline = Timer(limit, () => client.close(force: true));
    try {
      return await operation(client);
    } on TimeoutException {
      throw const WindowsUpdateException('连接超时，请稍后重试。');
    } on TlsException {
      throw const WindowsUpdateException('无法验证 GitHub 的 HTTPS 连接。');
    } on IOException {
      throw const WindowsUpdateException('无法连接 GitHub 或写入本地文件，请检查网络和磁盘。');
    } on FormatException {
      throw const WindowsUpdateException('GitHub 返回的发行信息格式不正确。');
    } finally {
      deadline.cancel();
      client.close(force: true);
    }
  }

  Future<HttpClientResponse> _request(
    HttpClient client,
    Uri uri,
    String accept,
  ) async {
    final request = await client.getUrl(uri).timeout(_idle);
    request.followRedirects = false;
    request.headers
      ..set(HttpHeaders.userAgentHeader, 'FocusFlow-Windows-Updater')
      ..set(HttpHeaders.acceptHeader, accept)
      ..set(HttpHeaders.acceptEncodingHeader, 'identity');
    return request.close().timeout(_idle);
  }

  void _ensureOk(HttpClientResponse response) {
    if (response.statusCode == HttpStatus.ok) return;
    if (response.statusCode == 403 || response.statusCode == 429) {
      throw const WindowsUpdateException('GitHub 暂时限制更新请求，请稍后重试。');
    }
    throw WindowsUpdateException(
      'GitHub 返回 HTTP ${response.statusCode}，请稍后重试。',
    );
  }

  Future<WindowsUpdate?> check(String installed, WindowsPackageKind package) =>
      _network(const Duration(seconds: 55), (client) async {
        final releases = <dynamic>[];
        for (var page = 1; page <= 4; page++) {
          final uri = Uri.https(
            'api.github.com',
            '/repos/$_ownerRepo/releases',
            {'per_page': '100', 'page': '$page'},
          );
          final response = await _request(
            client,
            uri,
            'application/vnd.github+json',
          );
          _ensureOk(response);
          final bytes = <int>[];
          await for (final chunk in response.timeout(_idle)) {
            if (bytes.length + chunk.length > 4 * 1024 * 1024) {
              throw const WindowsUpdateException('GitHub 发行信息过大。');
            }
            bytes.addAll(chunk);
          }
          final decoded = jsonDecode(utf8.decode(bytes));
          if (decoded is! List<dynamic> || decoded.length > 100) {
            throw const WindowsUpdateException('GitHub 返回的发行信息格式不正确。');
          }
          releases.addAll(decoded);
          if (decoded.length < 100) {
            return selectWindowsUpdate(releases, installed, package);
          }
        }
        throw const WindowsUpdateException('发行记录过多，无法完整检查。');
      });

  Future<HttpClientResponse> _downloadResponse(
    HttpClient client,
    Uri url,
  ) async {
    for (var redirects = 0; redirects <= 3; redirects++) {
      final response = await _request(client, url, 'application/octet-stream');
      if (!{301, 302, 303, 307, 308}.contains(response.statusCode)) {
        _ensureOk(response);
        return response;
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      final next = location == null ? null : url.resolve(location);
      if (next == null || !isWindowsAssetRedirectAllowed(next)) {
        throw const WindowsUpdateException('已拒绝非官方的下载跳转。');
      }
      // Do not drain a redirect body from the network.
      await response.listen(null).cancel();
      url = next;
    }
    throw const WindowsUpdateException('下载跳转过多。');
  }

  Future<File> download(WindowsUpdate update) async {
    Directory? staging;
    try {
      final folder = await Directory.systemTemp.createTemp('FocusFlow-Update-');
      staging = folder;
      final separator = Platform.pathSeparator;
      final temporary = File('${folder.path}${separator}download.partial');
      await _network(const Duration(minutes: 5), (client) async {
        final response = await _downloadResponse(client, update.url);
        if (response.contentLength >= 0 &&
            response.contentLength != update.size) {
          throw const WindowsUpdateException('下载文件大小不匹配。');
        }
        final handle = await temporary.open(mode: FileMode.write);
        try {
          var count = 0;
          await for (final chunk in response.timeout(_idle)) {
            count += chunk.length;
            if (count > update.size) {
              throw const WindowsUpdateException('下载文件超出预期大小。');
            }
            await handle.writeFrom(chunk);
          }
          if (count != update.size) {
            throw const WindowsUpdateException('下载没有完成。');
          }
          await handle.flush();
        } finally {
          await handle.close();
        }
      });
      await verifyWindowsUpdateFile(temporary, update);
      return await temporary.rename('${folder.path}$separator${update.name}');
    } catch (error) {
      if (staging != null) {
        try {
          await staging.delete(recursive: true);
        } on FileSystemException {
          // A partial file never receives the installer's executable name.
        }
      }
      if (error is WindowsUpdateException) rethrow;
      if (error is FileSystemException) {
        throw const WindowsUpdateException('无法保存更新，请检查磁盘空间及本地权限。');
      }
      rethrow;
    }
  }
}

/// Also used immediately before handoff; a changed file must not be launched.
Future<void> verifyWindowsUpdateFile(File file, WindowsUpdate update) async {
  if (await file.length() != update.size) {
    throw const WindowsUpdateException('文件大小不匹配。');
  }
  final digest = await sha256.bind(file.openRead(0, update.size)).single;
  if (digest.toString() != update.hash || await file.length() != update.size) {
    throw const WindowsUpdateException('文件 SHA-256 不匹配，已停止更新。');
  }
}
