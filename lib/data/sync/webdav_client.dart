/// WebDAV 客户端（V1.0.0 同步传输层）。
///
/// 刻意保持纯 `dart:io` 实现：不引入第三方 HTTP / XML / 加密包，避免为了一个
/// 传输层改动 `pubspec.yaml`。RFC 7616 Digest 需要的 MD5 在本文件内手写，
/// PROPFIND 的 Multi-Status XML 用与命名空间前缀无关的轻量解析。
///
/// 安全约定：
/// * 默认只接受 HTTPS；只有显式 [WebDavClient.allowInsecureHttp] 才允许明文
///   HTTP，且「向用户展示风险警告」由调用方负责（见 [WebDavClient.insecureHttpWarning]）。
/// * [WebDavException.toString] 绝不输出密码或 Authorization 头。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// 错误分类，方便上层决定是重试、提示改密码还是提示换地址。
enum WebDavErrorType {
  /// 参数或配置不合法（协议、路径、Depth 等）。
  invalidArgument,

  /// 未显式允许却使用了明文 HTTP。
  insecureTransport,

  /// 401 / 403。
  unauthorized,

  /// 404 / 410。
  notFound,

  /// 其他非 2xx 状态码（含 405、409、5xx、3xx）。
  http,

  /// 连接失败、TLS 失败、HTTP 传输中断。
  network,

  /// connectTimeout / readTimeout 触发。
  timeout,

  /// [WebDavClient.dispose] 取消掉的请求。
  cancelled,

  /// XML / 日期 / 编码解析失败。
  parse,

  /// 兜底。
  unknown,
}

/// 所有 WebDAV 失败都转成这个异常。
///
/// 只保存我们自己生成的错误描述，不保存 password、Authorization 头，也不把底层
/// 异常的 message 拼进来（底层 `HttpException` / `SocketException` 的 message
/// 可能带完整 URL 或头信息）。[toString] 还会再做一次脱敏。
class WebDavException implements Exception {
  const WebDavException(
    this.message, {
    this.type = WebDavErrorType.unknown,
    this.statusCode,
    this.method,
    this.path,
  });

  final String message;
  final WebDavErrorType type;
  final int? statusCode;
  final String? method;
  final String? path;

  @override
  String toString() {
    final StringBuffer buffer = StringBuffer('WebDavException[${type.name}]');
    final int? code = statusCode;
    if (code != null) buffer.write(' HTTP $code');
    final String? verb = method;
    if (verb != null) buffer.write(' $verb');
    final String? where = path;
    if (where != null) buffer.write(' ${_redact(where)}');
    buffer.write(': ${_redact(message)}');
    return buffer.toString();
  }

  /// 即便调用方自己构造异常时手滑塞进了认证头，也不会被打印出来。
  ///
  /// 只匹配明确的凭据形态，避免把「Digest algorithm=SHA-256」这类普通说明文字
  /// 一起吞掉。
  static String _redact(String value) => value
      .replaceAll(
        RegExp(r'authorization\s*[:=]', caseSensitive: false),
        '[REDACTED]',
      )
      .replaceAllMapped(
        RegExp(r'\bBasic\s+[A-Za-z0-9+/=]{8,}'),
        (Match _) => 'Basic [REDACTED]',
      )
      .replaceAllMapped(
        RegExp(r'\bBearer\s+[A-Za-z0-9._\-]{8,}'),
        (Match _) => 'Bearer [REDACTED]',
      )
      .replaceAllMapped(
        RegExp(r'\bDigest\s+[^\r\n]*response="[^"]*"[^\r\n]*'),
        (Match _) => 'Digest [REDACTED]',
      );
}

/// 一个 WebDAV 资源的元数据。
///
/// [list] 会填满解析自 Multi-Status 的字段；[head] 只会填响应头能给出的字段。
class WebDavResource {
  const WebDavResource({
    required this.href,
    required this.path,
    this.displayName,
    this.contentLength,
    this.lastModified,
    this.etag,
    this.contentType,
    this.isCollection = false,
  });

  /// 服务器原样返回的 href（可能是绝对 URL，也可能是 percent-encoded 路径）。
  final String href;

  /// 解码后的路径，便于和本地路径比较。
  final String path;

  final String? displayName;
  final int? contentLength;
  final DateTime? lastModified;
  final String? etag;
  final String? contentType;

  /// `resourcetype` 中含 `collection`，即目录。
  final bool isCollection;

  @override
  String toString() =>
      'WebDavResource($path, length=$contentLength, collection=$isCollection)';
}

/// 纯 Dart 的 MD5（RFC 1321），输出 32 位小写十六进制。
///
/// 项目没有直接依赖 `package:crypto`（只作为传递依赖存在），而本任务不允许改
/// `pubspec.yaml`，因此手写一份给 RFC 7616 Digest 认证使用。公开导出也便于测试
/// 与上层校验 Digest response。
String md5Hex(String input) => _hex(_md5Bytes(utf8.encode(input)));

const List<int> _kMd5K = <int>[
  0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, //
  0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
  0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
  0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
  0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa,
  0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
  0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed,
  0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
  0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
  0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
  0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05,
  0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
  0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039,
  0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
  0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
  0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
];

const List<int> _kMd5S = <int>[
  7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, //
  5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
  4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
  6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
];

int _mask32(int value) => value & 0xFFFFFFFF;

int _rotl32(int value, int shift) =>
    _mask32((value << shift) | (value >>> (32 - shift)));

List<int> _md5Bytes(List<int> input) {
  final BytesBuilder builder = BytesBuilder();
  builder.add(input);
  builder.addByte(0x80);
  while (builder.length % 64 != 56) {
    builder.addByte(0);
  }
  final int bitLength = input.length * 8;
  for (int i = 0; i < 8; i++) {
    builder.addByte((bitLength >>> (8 * i)) & 0xFF);
  }
  final Uint8List padded = builder.takeBytes();

  int a0 = 0x67452301;
  int b0 = 0xefcdab89;
  int c0 = 0x98badcfe;
  int d0 = 0x10325476;

  for (int offset = 0; offset < padded.length; offset += 64) {
    final List<int> m = List<int>.generate(
      16,
      (int i) =>
          padded[offset + i * 4] |
          (padded[offset + i * 4 + 1] << 8) |
          (padded[offset + i * 4 + 2] << 16) |
          (padded[offset + i * 4 + 3] << 24),
      growable: false,
    );
    int a = a0;
    int b = b0;
    int c = c0;
    int d = d0;
    for (int i = 0; i < 64; i++) {
      late final int f;
      late final int g;
      if (i < 16) {
        f = (b & c) | (_mask32(~b) & d);
        g = i;
      } else if (i < 32) {
        f = (d & b) | (_mask32(~d) & c);
        g = (5 * i + 1) & 15;
      } else if (i < 48) {
        f = b ^ c ^ d;
        g = (3 * i + 5) & 15;
      } else {
        f = c ^ (b | _mask32(~d));
        g = (7 * i) & 15;
      }
      final int sum = _mask32(a + f + _kMd5K[i] + m[g]);
      final int nextB = _mask32(b + _rotl32(sum, _kMd5S[i]));
      a = d;
      d = c;
      c = b;
      b = nextB;
    }
    a0 = _mask32(a0 + a);
    b0 = _mask32(b0 + b);
    c0 = _mask32(c0 + c);
    d0 = _mask32(d0 + d);
  }

  final BytesBuilder out = BytesBuilder();
  for (final int word in <int>[a0, b0, c0, d0]) {
    out.addByte(word & 0xFF);
    out.addByte((word >>> 8) & 0xFF);
    out.addByte((word >>> 16) & 0xFF);
    out.addByte((word >>> 24) & 0xFF);
  }
  return out.takeBytes();
}

String _hex(List<int> bytes) {
  const String digits = '0123456789abcdef';
  final StringBuffer buffer = StringBuffer();
  for (final int byte in bytes) {
    buffer.write(digits[(byte >>> 4) & 0x0F]);
    buffer.write(digits[byte & 0x0F]);
  }
  return buffer.toString();
}

/// 解析出的 Digest challenge（只保留本实现需要的字段）。
class _DigestChallenge {
  const _DigestChallenge({
    required this.realm,
    required this.nonce,
    required this.qop,
    required this.algorithm,
    this.opaque,
  });

  final String realm;
  final String nonce;
  final String qop;
  final String algorithm;
  final String? opaque;
}

/// 纯 `dart:io` 的 WebDAV 客户端。
///
/// 路径参数是**未编码的相对路径**（如 `FocusFlow/snapshot.json` 或
/// `FocusFlow/`），客户端负责逐段 percent-encode；不要传完整 URL。
/// 所有方法失败时抛 [WebDavException]，不会抛底层 `SocketException` 等。
class WebDavClient {
  WebDavClient({
    required this.baseUri,
    this.username = '',
    this.password = '',
    this.deviceId = '',
    this.allowInsecureHttp = false,
    this.connectTimeout = const Duration(seconds: 10),
    this.readTimeout = const Duration(seconds: 30),
    HttpClient? httpClient,
  }) {
    final String scheme = baseUri.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') {
      throw WebDavException(
        '不支持的协议 "$scheme"，只允许 https（或显式允许的 http）',
        type: WebDavErrorType.invalidArgument,
        path: _exceptionPath(baseUri.path),
      );
    }
    if (scheme == 'http' && !allowInsecureHttp) {
      throw const WebDavException(
        '默认只允许 HTTPS；如必须使用明文 HTTP，请显式设置 allowInsecureHttp=true，并由调用方向用户展示风险警告',
        type: WebDavErrorType.insecureTransport,
      );
    }
    if (baseUri.host.isEmpty) {
      throw const WebDavException(
        '服务器地址缺少 host',
        type: WebDavErrorType.invalidArgument,
      );
    }

    // 若调用方给的 baseUri 里混入了 userinfo，构造 URL 时一律剥掉，避免它出现在
    // 请求头、日志或异常里。
    final String authority = _authorityWithoutUserInfo(baseUri.authority);
    String rootPath = baseUri.path.isEmpty ? '/' : baseUri.path;
    if (!rootPath.endsWith('/')) {
      rootPath = '$rootPath/';
    }
    _rootUrl = '$scheme://$authority$rootPath';

    _client = httpClient ?? HttpClient();
    _client.connectionTimeout = connectTimeout;
  }

  /// 服务器根地址，末尾应有 `/`（如 `https://dav.example.com/remote.php/dav/`）。
  final Uri baseUri;

  final String username;
  final String password;
  final String deviceId;

  /// 是否允许明文 HTTP。默认 false；置 true 时调用方需自行向用户展示警告。
  final bool allowInsecureHttp;

  final Duration connectTimeout;
  final Duration readTimeout;

  /// 交给调用方展示的明文传输警告文案。
  static const String insecureHttpWarning =
      '当前使用明文 HTTP 传输，账号密码与同步内容可能被窃听或篡改，请改用 HTTPS。';

  /// 当前是否处于明文 HTTP 模式。
  bool get isInsecureHttp => baseUri.scheme.toLowerCase() == 'http';

  late final HttpClient _client;
  late final String _rootUrl;
  final Random _random = Random.secure();
  int _nonceCount = 0;
  bool _disposed = false;

  static String _authorityWithoutUserInfo(String authority) {
    final int at = authority.lastIndexOf('@');
    return at >= 0 ? authority.substring(at + 1) : authority;
  }

  String get _safeDeviceId {
    final String cleaned = deviceId.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');
    return cleaned.isEmpty ? 'device' : cleaned;
  }

  String get _userAgent => 'FocusFlow-WebDAV/1.0 ($_safeDeviceId)';

  /// 检查连通性与凭据，成功返回 true，失败抛 [WebDavException]。
  ///
  /// 用 PROPFIND 请求根目录；[depth] 仅接受 0 或 1。
  Future<bool> testConnection({int depth = 0}) => _guard(
        'PROPFIND',
        '/',
        () async {
          final int checkedDepth = _checkDepth(depth);
          final HttpClientResponse response = await _send(
            'PROPFIND',
            Uri.parse(_rootUrl),
            headers: <String, String>{
              'Depth': '$checkedDepth',
              'Content-Type': _xmlContentType,
            },
            body: utf8.encode(_propfindBody),
          );
          final int code = response.statusCode;
          await _drain(response);
          _requireSuccess(code, 'PROPFIND', '/');
          return true;
        },
      );

  /// 确保目录存在。MKCOL 返回 405 表示目录已存在，按成功处理。
  Future<void> ensureDirectory(String path) => _guard(
        'MKCOL',
        path,
        () async {
          final HttpClientResponse response =
              await _send('MKCOL', _resolve(path));
          final int code = response.statusCode;
          await _drain(response);
          if (code >= 200 && code < 300) return;
          if (code == HttpStatus.methodNotAllowed) return;
          _requireSuccess(code, 'MKCOL', path);
        },
      );

  /// 列目录（PROPFIND Depth: 1）。
  ///
  /// 解析 `href` / `displayname` / `getcontentlength` / `getlastmodified`，另外带上
  /// `getetag` 与 `resourcetype`。返回结果会过滤掉目录自身那一条 response。
  Future<List<WebDavResource>> list(String path) => _guard(
        'PROPFIND',
        path,
        () async {
          final Uri uri = _resolve(path);
          final HttpClientResponse response = await _send(
            'PROPFIND',
            uri,
            headers: <String, String>{
              'Depth': '1',
              'Content-Type': _xmlContentType,
            },
            body: utf8.encode(_propfindBody),
          );
          final int code = response.statusCode;
          final Uint8List body = await _readBody(response);
          _requireSuccess(code, 'PROPFIND', path);
          return _parseMultiStatus(utf8.decode(body), uri);
        },
      );

  /// 下载文件内容。
  Future<Uint8List> get(String path) => _guard(
        'GET',
        path,
        () async {
          final HttpClientResponse response =
              await _send('GET', _resolve(path));
          final int code = response.statusCode;
          final Uint8List body = await _readBody(response);
          _requireSuccess(code, 'GET', path);
          return body;
        },
      );

  /// 上传文件内容。
  ///
  /// [atomic] 为 true 时先 PUT 到 `<path>.tmp-<deviceId>`，再 MOVE 到目标路径，
  /// 避免其他设备读到写了一半的快照；MOVE 失败会尽力清理临时文件后抛出原异常。
  Future<void> put(String path, List<int> content, {bool atomic = false}) =>
      _guard(
        'PUT',
        path,
        () async {
          if (!atomic) {
            await _putOne(path, content);
            return;
          }
          final String temporary = '$path.tmp-$_safeDeviceId';
          await _putOne(temporary, content);
          try {
            await _move(temporary, path);
          } catch (_) {
            try {
              await _deleteRaw(temporary);
            } catch (_) {
              // 清理失败不掩盖 MOVE 的原始错误。
            }
            rethrow;
          }
        },
      );

  /// 删除文件/目录。
  Future<void> delete(String path) => _guard(
        'DELETE',
        path,
        () async {
          final HttpClientResponse response =
              await _send('DELETE', _resolve(path));
          final int code = response.statusCode;
          await _drain(response);
          _requireSuccess(code, 'DELETE', path);
        },
      );

  /// 只取元数据，不下载正文。
  Future<WebDavResource> head(String path) => _guard(
        'HEAD',
        path,
        () async {
          final Uri uri = _resolve(path);
          final HttpClientResponse response = await _send('HEAD', uri);
          final int code = response.statusCode;
          final String? length =
              response.headers.value(HttpHeaders.contentLengthHeader);
          final String? modified =
              response.headers.value(HttpHeaders.lastModifiedHeader);
          final String? etag = response.headers.value(HttpHeaders.etagHeader);
          final String? type =
              response.headers.value(HttpHeaders.contentTypeHeader);
          await _drain(response);
          _requireSuccess(code, 'HEAD', path);
          return WebDavResource(
            href: uri.path,
            path: _safeDecode(uri.path),
            contentLength: length == null ? null : int.tryParse(length.trim()),
            lastModified: _parseDate(modified),
            etag: etag,
            contentType: type,
          );
        },
      );

  /// 释放连接并取消所有进行中的请求；之后所有调用都抛 `cancelled`。
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _client.close(force: true);
  }

  // ---------------------------------------------------------------------------
  // 请求与认证
  // ---------------------------------------------------------------------------

  static const String _xmlContentType = 'application/xml; charset=utf-8';

  static const String _propfindBody =
      '<?xml version="1.0" encoding="utf-8"?>'
      '<D:propfind xmlns:D="DAV:">'
      '<D:prop>'
      '<D:displayname/>'
      '<D:getcontentlength/>'
      '<D:getlastmodified/>'
      '<D:getetag/>'
      '<D:resourcetype/>'
      '</D:prop>'
      '</D:propfind>';

  Future<HttpClientResponse> _send(
    String method,
    Uri uri, {
    Map<String, String> headers = const <String, String>{},
    List<int>? body,
  }) async {
    _ensureUsable();
    final HttpClientResponse first =
        await _oneShot(method, uri, headers, body, _basicAuthorization());
    if (first.statusCode != HttpStatus.unauthorized) return first;

    final _DigestChallenge? challenge = _digestChallenge(first);
    if (challenge == null || username.isEmpty) return first;
    await _drain(first);
    return _oneShot(
      method,
      uri,
      headers,
      body,
      _digestAuthorization(challenge, method, uri),
    );
  }

  Future<HttpClientResponse> _oneShot(
    String method,
    Uri uri,
    Map<String, String> headers,
    List<int>? body,
    String? authorization,
  ) async {
    final HttpClientRequest request = await _client
        .openUrl(method, uri)
        .timeout(connectTimeout);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    headers.forEach((String name, String value) {
      request.headers.set(name, value);
    });
    final String? auth = authorization;
    if (auth != null) {
      request.headers.set(HttpHeaders.authorizationHeader, auth);
    }
    final List<int>? payload = body;
    if (payload != null) {
      request.contentLength = payload.length;
      request.add(payload);
    }
    final Future<HttpClientResponse> pending = request.close();
    return pending.timeout(readTimeout, onTimeout: () {
      request.abort();
      throw TimeoutException('读取响应超时');
    });
  }

  String? _basicAuthorization() {
    if (username.isEmpty && password.isEmpty) return null;
    return 'Basic ${base64Encode(utf8.encode('$username:$password'))}';
  }

  _DigestChallenge? _digestChallenge(HttpClientResponse response) {
    final List<String>? values =
        response.headers[HttpHeaders.wwwAuthenticateHeader];
    if (values == null) return null;
    final RegExp start = RegExp(r'(?:^|,)\s*Digest\s+', caseSensitive: false);
    for (final String value in values) {
      final Match? match = start.firstMatch(value);
      if (match == null) continue;
      final Map<String, String> params =
          _parseAuthParams(value.substring(match.end));
      final String? realm = params['realm'];
      final String? nonce = params['nonce'];
      if (realm == null || nonce == null) continue;
      return _DigestChallenge(
        realm: realm,
        nonce: nonce,
        qop: params['qop'] ?? '',
        algorithm: params['algorithm'] ?? 'MD5',
        opaque: params['opaque'],
      );
    }
    return null;
  }

  static Map<String, String> _parseAuthParams(String body) {
    final Map<String, String> params = <String, String>{};
    final RegExp pair = RegExp(
      r'(\w+)\s*=\s*(?:"((?:[^"\\]|\\.)*)"|([^,\s]+))',
    );
    for (final Match match in pair.allMatches(body)) {
      final String key = match.group(1)!.toLowerCase();
      final String? quoted = match.group(2);
      final String value = quoted != null
          ? quoted.replaceAll(r'\"', '"').replaceAll(r'\\', r'\')
          : (match.group(3) ?? '');
      if (!params.containsKey(key)) params[key] = value;
    }
    return params;
  }

  String _digestAuthorization(
    _DigestChallenge challenge,
    String method,
    Uri uri,
  ) {
    final String algorithm = challenge.algorithm.toUpperCase();
    if (algorithm != 'MD5' && algorithm != 'MD5-SESS') {
      throw WebDavException(
        '服务器要求的 Digest algorithm=${challenge.algorithm} 不受支持（仅 MD5）',
        type: WebDavErrorType.unauthorized,
        method: method,
        path: _exceptionPath(uri.path),
      );
    }

    final String digestUri = _digestUri(uri);
    String ha1 = md5Hex('$username:${challenge.realm}:$password');
    final String ha2 = md5Hex('$method:$digestUri');
    final String cnonce = _newCnonce();
    final int count = ++_nonceCount;
    final String nc = count.toRadixString(16).padLeft(8, '0');
    final String qop = challenge.qop
            .split(',')
            .map((String value) => value.trim().toLowerCase())
            .contains('auth')
        ? 'auth'
        : '';
    if (algorithm == 'MD5-SESS') {
      ha1 = md5Hex('$ha1:${challenge.nonce}:$cnonce');
    }
    final String response = qop == 'auth'
        ? md5Hex('$ha1:${challenge.nonce}:$nc:$cnonce:auth:$ha2')
        : md5Hex('$ha1:${challenge.nonce}:$ha2'); // RFC 2069 兼容（无 qop）

    final StringBuffer buffer = StringBuffer('Digest ');
    buffer.write('username="${_quote(username)}", ');
    buffer.write('realm="${_quote(challenge.realm)}", ');
    buffer.write('nonce="${_quote(challenge.nonce)}", ');
    buffer.write('uri="$digestUri", ');
    buffer.write('response="$response", ');
    buffer.write('algorithm=$algorithm');
    if (qop == 'auth') {
      buffer.write(', qop=auth, nc=$nc, cnonce="$cnonce"');
    }
    final String? opaque = challenge.opaque;
    if (opaque != null) {
      buffer.write(', opaque="${_quote(opaque)}"');
    }
    return buffer.toString();
  }

  static String _quote(String value) =>
      value.replaceAll(r'\', r'\\').replaceAll('"', r'\"');

  String _newCnonce() => List<int>.generate(
        12,
        (int _) => _random.nextInt(256),
        growable: false,
      ).map((int b) => b.toRadixString(16).padLeft(2, '0')).join();

  static String _digestUri(Uri uri) =>
      uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;

  // ---------------------------------------------------------------------------
  // URL / 响应处理
  // ---------------------------------------------------------------------------

  Uri _resolve(String relativePath) {
    if (relativePath.isEmpty) return Uri.parse(_rootUrl);
    final String normalized = relativePath.replaceAll(r'\', '/');
    final String trimmed =
        normalized.startsWith('/') ? normalized.substring(1) : normalized;
    final String encoded = trimmed.split('/').map((String segment) {
      if (segment.isEmpty) return '';
      if (segment == '.' || segment == '..') {
        throw WebDavException(
          '路径不合法：不允许 "." 或 ".." 段',
          type: WebDavErrorType.invalidArgument,
          path: _exceptionPath(relativePath),
        );
      }
      return Uri.encodeComponent(segment);
    }).join('/');
    return Uri.parse('$_rootUrl$encoded');
  }

  Future<Uint8List> _readBody(HttpClientResponse response) async {
    final BytesBuilder builder = BytesBuilder();
    await response.timeout(readTimeout).forEach(builder.add);
    return builder.takeBytes();
  }

  Future<void> _drain(HttpClientResponse response) async {
    await response.timeout(readTimeout).drain<void>();
  }

  Future<void> _putOne(String path, List<int> content) async {
    final HttpClientResponse response = await _send(
      'PUT',
      _resolve(path),
      headers: <String, String>{
        'Content-Type': 'application/octet-stream',
      },
      body: content,
    );
    final int code = response.statusCode;
    await _drain(response);
    _requireSuccess(code, 'PUT', path);
  }

  Future<void> _move(String from, String to) async {
    final Uri destination = _resolve(to);
    final HttpClientResponse response = await _send(
      'MOVE',
      _resolve(from),
      headers: <String, String>{
        'Destination': destination.toString(),
        'Overwrite': 'T',
      },
    );
    final int code = response.statusCode;
    await _drain(response);
    _requireSuccess(code, 'MOVE', to);
  }

  Future<void> _deleteRaw(String path) async {
    final HttpClientResponse response =
        await _send('DELETE', _resolve(path));
    final int code = response.statusCode;
    await _drain(response);
    _requireSuccess(code, 'DELETE', path);
  }

  int _checkDepth(int depth) {
    if (depth != 0 && depth != 1) {
      throw const WebDavException(
        'PROPFIND Depth 只支持 0 或 1',
        type: WebDavErrorType.invalidArgument,
      );
    }
    return depth;
  }

  void _requireSuccess(int code, String method, String path) {
    if (code >= 200 && code < 300) return;
    throw WebDavException(
      _statusMessage(code),
      type: _typeForStatus(code),
      statusCode: code,
      method: method,
      path: _exceptionPath(path),
    );
  }

  static String _statusMessage(int code) {
    if (code == HttpStatus.unauthorized) {
      return '认证失败（HTTP 401），请检查用户名与密码';
    }
    if (code == HttpStatus.forbidden) return '没有访问权限（HTTP 403）';
    if (code == HttpStatus.notFound) return '资源不存在（HTTP 404）';
    if (code >= 300 && code < 400) {
      return '服务器要求重定向（HTTP $code），请检查地址末尾是否缺少 "/"';
    }
    return '服务器返回 HTTP $code';
  }

  static WebDavErrorType _typeForStatus(int code) {
    if (code == HttpStatus.unauthorized || code == HttpStatus.forbidden) {
      return WebDavErrorType.unauthorized;
    }
    if (code == HttpStatus.notFound || code == HttpStatus.gone) {
      return WebDavErrorType.notFound;
    }
    return WebDavErrorType.http;
  }

  /// 解析 207 Multi-Status；标签匹配忽略命名空间前缀（D: / d: / 无前缀都可）。
  List<WebDavResource> _parseMultiStatus(String xml, Uri requestUri) {
    final List<WebDavResource> result = <WebDavResource>[];
    final RegExp responseTag = RegExp(
      r'<(?:[\w.\-]+:)?response\b[^>]*>([\s\S]*?)</(?:[\w.\-]+:)?response>',
      caseSensitive: false,
    );
    final RegExp collectionTag = RegExp(
      r'<(?:[\w.\-]+:)?collection\b',
      caseSensitive: false,
    );
    for (final Match match in responseTag.allMatches(xml)) {
      final String block = match.group(1) ?? '';
      final String? href = _tagText(block, 'href');
      if (href == null) continue;
      final String? length = _tagText(block, 'getcontentlength');
      final String? modified = _tagText(block, 'getlastmodified');
      result.add(
        WebDavResource(
          href: href,
          path: _decodeHref(href),
          displayName: _tagText(block, 'displayname'),
          contentLength: length == null ? null : int.tryParse(length),
          lastModified: _parseDate(modified),
          etag: _tagText(block, 'getetag'),
          isCollection: collectionTag.hasMatch(block),
        ),
      );
    }
    // 目录自身的 response 不是「列表项」，过滤掉。
    final String self = _stripTrailingSlash(_safeDecode(requestUri.path));
    return result
        .where(
          (WebDavResource item) => _stripTrailingSlash(item.path) != self,
        )
        .toList(growable: false);
  }

  static String? _tagText(String block, String localName) {
    final RegExp tag = RegExp(
      '<(?:[\\w.\\-]+:)?$localName\\b[^>]*>([\\s\\S]*?)'
      '</(?:[\\w.\\-]+:)?$localName>',
      caseSensitive: false,
    );
    final Match? match = tag.firstMatch(block);
    if (match == null) return null;
    return _decodeXmlEntities((match.group(1) ?? '').trim());
  }

  static String _decodeXmlEntities(String value) => value
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAllMapped(
        RegExp(r'&#x([0-9a-fA-F]+);'),
        (Match m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
      )
      .replaceAllMapped(
        RegExp(r'&#(\d+);'),
        (Match m) => String.fromCharCode(int.parse(m.group(1)!)),
      )
      .replaceAll('&amp;', '&');

  static String _decodeHref(String href) {
    final String raw = href.trim();
    final Uri? parsed = Uri.tryParse(raw);
    final String path = parsed != null &&
            (parsed.scheme == 'http' || parsed.scheme == 'https')
        ? parsed.path
        : raw;
    return _safeDecode(path);
  }

  static String _safeDecode(String value) {
    try {
      return Uri.decodeFull(value);
    } on FormatException {
      return value;
    }
  }

  static String _stripTrailingSlash(String path) =>
      path.length > 1 && path.endsWith('/')
          ? path.substring(0, path.length - 1)
          : path;

  static DateTime? _parseDate(String? value) {
    if (value == null || value.isEmpty) return null;
    try {
      return HttpDate.parse(value);
    } catch (_) {
      return DateTime.tryParse(value);
    }
  }

  // ---------------------------------------------------------------------------
  // 异常收口
  // ---------------------------------------------------------------------------

  void _ensureUsable() {
    if (_disposed) {
      throw const WebDavException(
        '客户端已释放，请求被取消',
        type: WebDavErrorType.cancelled,
      );
    }
  }

  /// 去掉 path 里可能混入的 scheme / userinfo / query，并抹掉密码。
  String _exceptionPath(String path) {
    String clean = path;
    final int schemeEnd = clean.indexOf('://');
    if (schemeEnd >= 0) clean = clean.substring(schemeEnd + 3);
    final int at = clean.lastIndexOf('@');
    if (at >= 0) clean = clean.substring(at + 1);
    final int query = clean.indexOf('?');
    if (query >= 0) clean = clean.substring(0, query);
    if (password.isNotEmpty) clean = clean.replaceAll(password, '[REDACTED]');
    return clean.isEmpty ? '/' : clean;
  }

  Future<T> _guard<T>(
    String method,
    String path,
    Future<T> Function() action,
  ) async {
    final String safePath = _exceptionPath(path);
    try {
      return await action();
    } on WebDavException {
      rethrow;
    } on TimeoutException {
      throw WebDavException(
        '请求超时（connectTimeout=$connectTimeout, readTimeout=$readTimeout）',
        type: WebDavErrorType.timeout,
        method: method,
        path: safePath,
      );
    } on IOException {
      throw WebDavException(
        _disposed ? '请求已取消' : '网络或 HTTP 传输失败',
        type: _disposed
            ? WebDavErrorType.cancelled
            : WebDavErrorType.network,
        method: method,
        path: safePath,
      );
    } on FormatException {
      throw WebDavException(
        '响应内容解析失败',
        type: WebDavErrorType.parse,
        method: method,
        path: safePath,
      );
    } catch (_) {
      throw WebDavException(
        _disposed ? '请求已取消' : '请求失败',
        type: _disposed
            ? WebDavErrorType.cancelled
            : WebDavErrorType.unknown,
        method: method,
        path: safePath,
      );
    }
  }
}

/// 与项目里 `WebDavConfig` 命名习惯一致的主类名是 [WebDavClient]；这个别名让
/// 按协议缩写书写 `WebDAVClient` 的调用方也能直接使用。
typedef WebDAVClient = WebDavClient;
