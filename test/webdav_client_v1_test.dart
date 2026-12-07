/// WebDAV 客户端 V1 的主机端测试。
///
/// 全部用本机 `HttpServer` 做 mock，只绑定 127.0.0.1，不访问外网、不碰真实
/// WebDAV 服务，也不依赖 Flutter binding。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/sync/webdav_client.dart';

typedef _Handler = Future<void> Function(HttpRequest request, _Recorded recorded);

const String _username = 'alice';
const String _password = 's3cr3t-PASS';
const String _deviceId = 'device-A';

/// 一次被 mock server 收到的请求快照。
class _Recorded {
  _Recorded({
    required this.method,
    required this.path,
    required this.headers,
    required this.body,
  });

  final String method;
  final String path;
  final Map<String, String> headers;
  final Uint8List body;

  String? get authorization => headers['authorization'];
  String? get depth => headers['depth'];
  String? get destination => headers['destination'];

  String get text => utf8.decode(body);
}

const String _multiStatusXml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/dav/FocusFlow/</D:href>
    <D:propstat>
      <D:prop>
        <D:displayname>FocusFlow</D:displayname>
        <D:resourcetype><D:collection/></D:resourcetype>
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/dav/FocusFlow/a%20b.txt</D:href>
    <D:propstat>
      <D:prop>
        <D:displayname>a b.txt</D:displayname>
        <D:getcontentlength>12</D:getcontentlength>
        <D:getlastmodified>Wed, 02 Dec 2026 08:30:00 GMT</D:getlastmodified>
        <D:getetag>"etag-a"</D:getetag>
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/dav/FocusFlow/sub/</D:href>
    <D:propstat>
      <D:prop>
        <D:displayname>sub</D:displayname>
        <D:resourcetype><D:collection/></D:resourcetype>
        <D:getlastmodified>Tue, 01 Dec 2026 10:00:00 GMT</D:getlastmodified>
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
</D:multistatus>''';

/// 无命名空间前缀 + XML 实体，验证解析与前缀无关。
const String _noPrefixXml = '''<?xml version="1.0"?>
<multistatus xmlns="DAV:">
  <response>
    <href>/dav/FocusFlow/</href>
    <propstat><prop><resourcetype><collection/></resourcetype></prop></propstat>
  </response>
  <response>
    <href>/dav/FocusFlow/a%20%26%20b.txt</href>
    <propstat><prop>
      <displayname>a &amp; b.txt</displayname>
      <getcontentlength>7</getcontentlength>
    </prop></propstat>
  </response>
</multistatus>''';

void main() {
  late HttpServer server;
  late WebDavClient client;
  late _Handler handler;
  final List<_Recorded> requests = <_Recorded>[];
  final List<Object> handlerErrors = <Object>[];

  String baseUrl() => 'http://127.0.0.1:${server.port}/dav/';

  WebDavClient makeClient({Duration? readTimeout}) => WebDavClient(
        baseUri: Uri.parse(baseUrl()),
        username: _username,
        password: _password,
        deviceId: _deviceId,
        allowInsecureHttp: true,
        connectTimeout: const Duration(seconds: 3),
        readTimeout: readTimeout ?? const Duration(seconds: 3),
      );

  setUp(() async {
    requests.clear();
    handlerErrors.clear();
    handler = (HttpRequest request, _Recorded recorded) async {
      await _respond(request, HttpStatus.ok);
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      final Uint8List body = await _readBody(request);
      requests.add(
        _Recorded(
          method: request.method,
          path: request.uri.path,
          headers: <String, String>{
            for (final MapEntry<String, String> entry
                in _headersOf(request).entries)
              entry.key: entry.value,
          },
          body: body,
        ),
      );
      try {
        await handler(request, requests.last);
      } catch (error, stackTrace) {
        handlerErrors.add('$error\n$stackTrace');
        try {
          await request.response.close();
        } catch (_) {
          // 已经关闭就算了。
        }
      }
    });
    client = makeClient();
  });

  tearDown(() async {
    expect(handlerErrors, isEmpty, reason: 'mock server handler 不应抛异常');
    client.dispose();
    await server.close(force: true);
  });

  Future<WebDavException> expectFailure<T>(Future<T> Function() action) async {
    try {
      await action();
    } on WebDavException catch (error) {
      return error;
    }
    fail('预期抛出 WebDavException，但调用成功了');
  }

  group('MD5（Digest 依赖）', () {
    test('标准向量', () {
      expect(md5Hex(''), 'd41d8cd98f00b204e9800998ecf8427e');
      expect(md5Hex('abc'), '900150983cd24fb0d6963f7d28e17f72');
      expect(md5Hex('hello'), '5d41402abc4b2a76b9719d911017c592');
      expect(
        md5Hex('The quick brown fox jumps over the lazy dog'),
        '9e107d9d372bb6826bd81d3542a419d6',
      );
    });

    test('超过一个分块的长文本与 UTF-8', () {
      expect(md5Hex('a' * 1000), isNotEmpty);
      expect(md5Hex('专注不了一点'), hasLength(32));
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(md5Hex('中文')), isTrue);
    });
  });

  group('传输安全默认值', () {
    test('默认拒绝明文 HTTP，显式允许后才可用', () {
      expect(
        () => WebDavClient(
          baseUri: Uri.parse(baseUrl()),
          username: _username,
          password: _password,
          deviceId: _deviceId,
        ),
        throwsA(
          isA<WebDavException>().having(
            (WebDavException e) => e.type,
            'type',
            WebDavErrorType.insecureTransport,
          ),
        ),
      );
      expect(client.isInsecureHttp, isTrue);
      expect(WebDavClient.insecureHttpWarning, isNotEmpty);
    });

    test('不支持的协议直接拒绝', () {
      expect(
        () => WebDavClient(
          baseUri: Uri.parse('ftp://127.0.0.1/dav/'),
          allowInsecureHttp: true,
        ),
        throwsA(
          isA<WebDavException>().having(
            (WebDavException e) => e.type,
            'type',
            WebDavErrorType.invalidArgument,
          ),
        ),
      );
    });

    test('HTTPS 默认可用（无需 allowInsecureHttp）', () {
      final WebDavClient secure = WebDavClient(
        baseUri: Uri.parse('https://dav.example.com/dav/'),
        username: _username,
        password: _password,
        deviceId: _deviceId,
      );
      expect(secure.isInsecureHttp, isFalse);
      expect(secure.connectTimeout, const Duration(seconds: 10));
      expect(secure.readTimeout, const Duration(seconds: 30));
      secure.dispose();
    });
  });

  group('PROPFIND', () {
    test('testConnection 用 Depth 0 + Basic 认证', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(request, HttpStatus.multiStatus);
      };

      await expectLater(client.testConnection(), completion(isTrue));

      expect(requests, hasLength(1));
      expect(requests.single.method, 'PROPFIND');
      expect(requests.single.path, '/dav/');
      expect(requests.single.depth, '0');
      expect(
        requests.single.authorization,
        'Basic ${base64Encode(utf8.encode('$_username:$_password'))}',
      );
      expect(requests.single.text, contains('<D:propfind'));
      expect(requests.single.text, contains('getlastmodified'));
      expect(
        requests.first.headers['content-type'],
        contains('application/xml'),
      );
    });

    test('testConnection(depth: 1) 带上 Depth 1', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(request, HttpStatus.multiStatus);
      };

      await client.testConnection(depth: 1);

      expect(requests.single.depth, '1');
    });

    test('非法 Depth 参数直接拒绝，不发请求', () async {
      final WebDavException error =
          await expectFailure(() => client.testConnection(depth: 2));
      expect(error.type, WebDavErrorType.invalidArgument);
      expect(requests, isEmpty);
    });

    test('list 解析 href/displayname/length/lastmodified 并过滤自身', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(
          request,
          HttpStatus.multiStatus,
          body: _multiStatusXml,
          headers: <String, String>{'Content-Type': 'application/xml'},
        );
      };

      final List<WebDavResource> items = await client.list('FocusFlow');

      expect(requests.single.method, 'PROPFIND');
      expect(requests.single.depth, '1');
      expect(items, hasLength(2), reason: '目录自身应被过滤掉');

      final WebDavResource file = items[0];
      expect(file.href, '/dav/FocusFlow/a%20b.txt');
      expect(file.path, '/dav/FocusFlow/a b.txt');
      expect(file.displayName, 'a b.txt');
      expect(file.contentLength, 12);
      expect(file.lastModified, DateTime.utc(2026, 12, 2, 8, 30));
      expect(file.etag, '"etag-a"');
      expect(file.isCollection, isFalse);

      final WebDavResource directory = items[1];
      expect(directory.path, '/dav/FocusFlow/sub/');
      expect(directory.displayName, 'sub');
      expect(directory.isCollection, isTrue);
      expect(directory.contentLength, isNull);
      expect(directory.lastModified, DateTime.utc(2026, 12, 1, 10));
    });

    test('list 支持无前缀命名空间与 XML 实体', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(request, HttpStatus.multiStatus, body: _noPrefixXml);
      };

      final List<WebDavResource> items = await client.list('FocusFlow/');
      expect(items, hasLength(1));
      expect(items.single.path, '/dav/FocusFlow/a & b.txt');
      expect(items.single.displayName, 'a & b.txt');
      expect(items.single.contentLength, 7);
    });
  });

  group('GET / PUT / MKCOL / DELETE / HEAD', () {
    test('GET 原样返回字节', () async {
      final List<int> payload = <int>[0, 1, 2, 255, 10, 65];
      handler = (HttpRequest request, _Recorded recorded) async {
        request.response.statusCode = HttpStatus.ok;
        request.response.add(payload);
        await request.response.close();
      };

      final Uint8List result = await client.get('a.bin');

      expect(requests.single.method, 'GET');
      expect(requests.single.path, '/dav/a.bin');
      expect(result, Uint8List.fromList(payload));
    });

    test('PUT 直接写目标路径', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(request, HttpStatus.created);
      };

      await client.put('FocusFlow/snapshot.json', utf8.encode('{"v":1}'));

      final _Recorded recorded = requests.single;
      expect(recorded.method, 'PUT');
      expect(recorded.path, '/dav/FocusFlow/snapshot.json');
      expect(recorded.text, '{"v":1}');
      expect(recorded.headers['content-type'], 'application/octet-stream');
      expect(recorded.headers['content-length'], '7');
    });

    test('PUT(atomic) 先写临时文件再 MOVE', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(request, HttpStatus.created);
      };

      await client.put(
        'FocusFlow/snapshot.json',
        utf8.encode('payload'),
        atomic: true,
      );

      expect(requests, hasLength(2));
      expect(requests[0].method, 'PUT');
      expect(
        requests[0].path,
        '/dav/FocusFlow/snapshot.json.tmp-$_deviceId',
      );
      expect(requests[0].text, 'payload');
      expect(requests[1].method, 'MOVE');
      expect(
        requests[1].path,
        '/dav/FocusFlow/snapshot.json.tmp-$_deviceId',
      );
      expect(
        requests[1].destination,
        endsWith('/dav/FocusFlow/snapshot.json'),
      );
      expect(requests[1].headers['overwrite'], 'T');
    });

    test('PUT(atomic) 的 MOVE 失败会尽力清理临时文件并抛出原异常', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        if (recorded.method == 'MOVE') {
          await _respond(request, HttpStatus.internalServerError);
          return;
        }
        await _respond(request, HttpStatus.created);
      };

      final WebDavException error = await expectFailure(
        () => client.put('a.txt', <int>[1, 2, 3], atomic: true),
      );
      expect(error.statusCode, 500);
      expect(
        requests.map((_Recorded r) => r.method),
        <String>['PUT', 'MOVE', 'DELETE'],
      );
      expect(requests.last.path, '/dav/a.txt.tmp-$_deviceId');
    });

    test('MKCOL 201 视为创建成功', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(request, HttpStatus.created);
      };

      await client.ensureDirectory('FocusFlow');

      expect(requests.single.method, 'MKCOL');
      expect(requests.single.path, '/dav/FocusFlow');
    });

    test('MKCOL 405 视为目录已存在，不报错', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(request, HttpStatus.methodNotAllowed);
      };

      await expectLater(client.ensureDirectory('FocusFlow'), completes);
      expect(requests.single.method, 'MKCOL');
    });

    test('DELETE', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(request, HttpStatus.noContent);
      };

      await client.delete('FocusFlow/old.json');
      expect(requests.single.method, 'DELETE');
      expect(requests.single.path, '/dav/FocusFlow/old.json');
    });

    test('HEAD 返回响应头元数据', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        request.response.statusCode = HttpStatus.ok;
        request.response.headers
            .set(HttpHeaders.lastModifiedHeader, 'Wed, 02 Dec 2026 08:30:00 GMT');
        request.response.headers.set(HttpHeaders.etagHeader, '"etag-head"');
        request.response.headers
            .set(HttpHeaders.contentTypeHeader, 'application/json');
        await request.response.close();
      };

      final WebDavResource info = await client.head('FocusFlow/a.json');

      expect(requests.single.method, 'HEAD');
      expect(info.path, '/dav/FocusFlow/a.json');
      expect(info.lastModified, DateTime.utc(2026, 12, 2, 8, 30));
      expect(info.etag, '"etag-head"');
      expect(info.contentType, 'application/json');
    });
  });

  group('认证', () {
    test('401 且只有 Basic challenge 时抛 unauthorized，不重试', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(
          request,
          HttpStatus.unauthorized,
          headers: <String, String>{
            HttpHeaders.wwwAuthenticateHeader: 'Basic realm="focus"',
          },
        );
      };

      final WebDavException error =
          await expectFailure(() => client.get('a.txt'));
      expect(error.type, WebDavErrorType.unauthorized);
      expect(error.statusCode, 401);
      expect(requests, hasLength(1));
    });

    test('401 + Digest challenge 自动重试，且 response 符合 RFC 7616', () async {
      const String nonce = 'nonce-123';
      handler = (HttpRequest request, _Recorded recorded) async {
        if (recorded.authorization?.startsWith('Basic ') ?? false) {
          await _respond(
            request,
            HttpStatus.unauthorized,
            headers: <String, String>{
              HttpHeaders.wwwAuthenticateHeader:
                  'Basic realm="focus", Digest realm="focus-flow", '
                  'qop="auth,auth-int", nonce="$nonce", opaque="opq", '
                  'algorithm=MD5',
            },
          );
          return;
        }
        await _respond(request, HttpStatus.ok, body: 'ok');
      };

      final Uint8List body = await client.get('a.txt');

      expect(utf8.decode(body), 'ok');
      expect(requests, hasLength(2), reason: '先 Basic，再用 Digest 重试一次');
      expect(requests[0].authorization, startsWith('Basic '));

      final String digest = requests[1].authorization ?? '';
      expect(digest, startsWith('Digest '));
      final Map<String, String> params = _parseDigest(digest);
      expect(params['username'], _username);
      expect(params['realm'], 'focus-flow');
      expect(params['nonce'], nonce);
      expect(params['uri'], '/dav/a.txt');
      expect(params['qop'], 'auth');
      expect(params['algorithm'], 'MD5');
      expect(params['opaque'], 'opq');
      expect(params['nc'], '00000001');
      expect(params['cnonce'], isNotEmpty);

      final String ha1 = md5Hex('$_username:focus-flow:$_password');
      final String ha2 = md5Hex('GET:/dav/a.txt');
      expect(
        params['response'],
        md5Hex('$ha1:$nonce:${params['nc']}:${params['cnonce']}:auth:$ha2'),
      );
    });

    test('Digest 重试仍 401 时停止，不无限循环', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(
          request,
          HttpStatus.unauthorized,
          headers: <String, String>{
            HttpHeaders.wwwAuthenticateHeader:
                'Digest realm="focus", qop="auth", nonce="n", algorithm=MD5',
          },
        );
      };

      final WebDavException error =
          await expectFailure(() => client.get('a.txt'));
      expect(error.type, WebDavErrorType.unauthorized);
      expect(error.statusCode, 401);
      expect(requests, hasLength(2));
      expect(requests.last.authorization, startsWith('Digest '));
    });

    test('服务器要求不支持的 algorithm 时明确报错', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(
          request,
          HttpStatus.unauthorized,
          headers: <String, String>{
            HttpHeaders.wwwAuthenticateHeader:
                'Digest realm="focus", qop="auth", nonce="n", algorithm=SHA-256',
          },
        );
      };

      final WebDavException error =
          await expectFailure(() => client.get('a.txt'));
      expect(error.type, WebDavErrorType.unauthorized);
      expect(error.toString(), contains('SHA-256'));
    });
  });

  group('错误路径与异常收口', () {
    test('404 / 500 都转成带状态码的 WebDavException', () async {
      for (final int status in <int>[
        HttpStatus.notFound,
        HttpStatus.internalServerError,
      ]) {
        handler = (HttpRequest request, _Recorded recorded) async {
          await _respond(request, status);
        };

        final WebDavException error =
            await expectFailure(() => client.get('missing.txt'));
        expect(error.statusCode, status);
        expect(
          error.type,
          status == 404
              ? WebDavErrorType.notFound
              : WebDavErrorType.http,
        );
        expect(error.method, 'GET');
        expect(error.toString(), contains('missing.txt'));
      }
    });

    test('405 只对 MKCOL 特殊，其他方法仍抛异常', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(request, HttpStatus.methodNotAllowed);
      };

      final WebDavException error =
          await expectFailure(() => client.put('a.txt', <int>[1]));
      expect(error.statusCode, 405);
      expect(error.type, WebDavErrorType.http);
    });

    test('无 response 段的 XML 不会让客户端崩溃', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(request, HttpStatus.multiStatus, body: '\u{FFFF}非法');
      };

      final List<WebDavResource> items = await client.list('FocusFlow');
      expect(items, isEmpty);
    });

    test('非法 UTF-8 响应转成 parse 类型异常', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        request.response.statusCode = HttpStatus.multiStatus;
        request.response.add(<int>[0xFF, 0xFE, 0x00]);
        await request.response.close();
      };

      final WebDavException error =
          await expectFailure(() => client.list('FocusFlow'));
      expect(error.type, WebDavErrorType.parse);
    });

    test('路径含 ".." 时拒绝，避免越出根目录', () async {
      final WebDavException error =
          await expectFailure(() => client.get('../etc/passwd'));
      expect(error.type, WebDavErrorType.invalidArgument);
      expect(requests, isEmpty);
    });

    test('路径逐段 percent-encode', () async {
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(request, HttpStatus.ok);
      };

      await client.get('中文 空格/子目录.txt');

      expect(
        requests.single.path,
        '/dav/%E4%B8%AD%E6%96%87%20%E7%A9%BA%E6%A0%BC/'
        '%E5%AD%90%E7%9B%AE%E5%BD%95.txt',
      );
    });

    test('toString 不泄漏密码、userinfo、Authorization', () async {
      final WebDavClient leaky = WebDavClient(
        baseUri: Uri.parse(
          'http://$_username:$_password@127.0.0.1:${server.port}/dav/',
        ),
        username: _username,
        password: _password,
        deviceId: _deviceId,
        allowInsecureHttp: true,
      );
      addTearDown(leaky.dispose);
      handler = (HttpRequest request, _Recorded recorded) async {
        await _respond(
          request,
          HttpStatus.unauthorized,
          headers: <String, String>{
            HttpHeaders.wwwAuthenticateHeader: 'Basic realm="focus"',
          },
        );
      };

      final WebDavException error =
          await expectFailure(() => leaky.get('secret-$_password.bin'));
      final String text = error.toString();
      expect(text, isNot(contains(_password)));
      expect(
        text,
        isNot(contains(base64Encode(utf8.encode('$_username:$_password')))),
      );
      expect(text, isNot(contains('Authorization')));
      expect(text, isNot(contains('Basic ')));
      expect(text, contains('[REDACTED]'));

      // 即使有人手工把认证头塞进异常 message，也会被脱敏。
      final String manual = WebDavException(
        'Authorization: Basic ABCDEF123==, Digest response="deadbeef"',
      ).toString();
      expect(manual, isNot(contains('ABCDEF123==')));
      expect(manual, isNot(contains('deadbeef')));
      expect(manual, isNot(contains('Authorization')));
    });
  });

  group('超时与取消', () {
    test('readTimeout 生效并转成 timeout 异常', () async {
      final WebDavClient impatient = makeClient(
        readTimeout: const Duration(milliseconds: 250),
      );
      addTearDown(impatient.dispose);
      handler = (HttpRequest request, _Recorded recorded) async {
        // 故意不响应，等客户端超时。
        await Completer<void>().future;
      };

      final WebDavException error =
          await expectFailure(() => impatient.get('hang.bin'));
      expect(error.type, WebDavErrorType.timeout);
      expect(error.toString(), contains('readTimeout'));
    });

    test('dispose 后调用立即得到 cancelled', () async {
      client.dispose();
      final WebDavException error =
          await expectFailure(() => client.get('a.txt'));
      expect(error.type, WebDavErrorType.cancelled);
      expect(requests, isEmpty);
    });

    test('dispose 会取消进行中的请求', () async {
      final Completer<void> received = Completer<void>();
      handler = (HttpRequest request, _Recorded recorded) async {
        if (!received.isCompleted) received.complete();
        await Completer<void>().future;
      };

      final Future<Uint8List> pending = client.get('hang.bin');
      await received.future.timeout(const Duration(seconds: 2));
      client.dispose();

      final WebDavException error = await expectFailure(() => pending);
      expect(error.type, WebDavErrorType.cancelled);
    });

    test('dispose 可重复调用', () {
      client.dispose();
      expect(client.dispose, returnsNormally);
    });
  });
}

Map<String, String> _headersOf(HttpRequest request) {
  final Map<String, String> result = <String, String>{};
  request.headers.forEach((String name, List<String> values) {
    result[name.toLowerCase()] = values.join(', ');
  });
  return result;
}

Future<Uint8List> _readBody(HttpRequest request) async {
  final BytesBuilder builder = BytesBuilder();
  await for (final Uint8List chunk in request) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

Future<void> _respond(
  HttpRequest request,
  int status, {
  String body = '',
  Map<String, String> headers = const <String, String>{},
}) async {
  request.response.statusCode = status;
  headers.forEach((String name, String value) {
    request.response.headers.set(name, value);
  });
  if (body.isNotEmpty) {
    request.response.write(body);
  }
  await request.response.close();
}

Map<String, String> _parseDigest(String header) {
  final String body = header.substring('Digest '.length);
  final Map<String, String> params = <String, String>{};
  final RegExp pair = RegExp(r'(\w+)\s*=\s*(?:"([^"]*)"|([^,\s]+))');
  for (final Match match in pair.allMatches(body)) {
    params[match.group(1)!.toLowerCase()] =
        match.group(2) ?? match.group(3) ?? '';
  }
  return params;
}
