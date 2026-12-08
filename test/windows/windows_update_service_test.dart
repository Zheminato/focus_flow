import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/settings/update/windows_update_service.dart';

const _repo = 'https://github.com/Zheminato/focus_flow';
final _content = utf8.encode('FocusFlow sample asset');

Map<String, dynamic> _release(
  String version, {
  bool draft = false,
  bool prerelease = false,
  String? tag,
  String? digest,
  String? url,
  bool portable = false,
}) {
  tag ??= 'windows-v$version';
  final suffix = portable ? 'Portable.zip' : 'Setup.exe';
  final name = 'FocusFlow-$version-Windows-x64-$suffix';
  return {
    'tag_name': tag,
    'draft': draft,
    'prerelease': prerelease,
    'assets': [
      {
        'name': name,
        'state': 'uploaded',
        'size': _content.length,
        'digest': digest ?? 'sha256:${sha256.convert(_content)}',
        'browser_download_url': url ?? '$_repo/releases/download/$tag/$name',
      },
    ],
  };
}

WindowsUpdate _asset() => selectWindowsUpdate(
  [_release('1.0.2')],
  '1.0.1',
  WindowsPackageKind.setup,
)!;

void main() {
  test(
    'orders stable Windows versions numerically and ignores other releases',
    () {
      final releases = [
        _release('99.1.0', tag: 'v99.1.0'),
        _release('9.0.0', draft: true),
        _release('8.0.0', prerelease: true),
        _release('6.0.0', tag: 'windows-v6.0.0-rc.1'),
        _release('5.0.0', tag: 'windows-v5.0.0+1'),
        _release('4.0.0', tag: 'windows-v04.0.0'),
        _release('1.2.0'),
        _release('1.10.0'),
        _release('1.1.9'),
      ];
      final update = selectWindowsUpdate(
        releases,
        '1.2.0',
        WindowsPackageKind.setup,
      );
      expect(update?.version, '1.10.0');
      expect(
        selectWindowsUpdate(releases, '1.10.0', WindowsPackageKind.setup),
        isNull,
      );
      expect(
        selectWindowsUpdate(releases, '1.10.1', WindowsPackageKind.setup),
        isNull,
      );
      expect(parseWindowsVersion('1.0.0\n'), isNull);
    },
  );

  test('portable selection never substitutes a setup asset', () {
    final setup = _release('1.0.2');
    final portable = _release('1.0.2', portable: true);
    expect(
      () => selectWindowsUpdate([setup], '1.0.1', WindowsPackageKind.portable),
      throwsA(isA<WindowsUpdateException>()),
    );
    expect(
      selectWindowsUpdate(
        [portable],
        '1.0.1',
        WindowsPackageKind.portable,
      )?.name,
      'FocusFlow-1.0.2-Windows-x64-Portable.zip',
    );
  });

  test(
    'rejects invalid asset hash, duplicate asset, URL and malformed version',
    () {
      final duplicate = _release('1.0.2');
      (duplicate['assets'] as List).add((duplicate['assets'] as List).single);
      for (final release in [
        duplicate,
        _release('1.0.2', digest: ''),
        _release('1.0.2', digest: 'sha256:not-a-digest'),
        _release('1.0.2', url: 'https://example.com/FocusFlow.exe'),
        _release('1.0.2', url: '$_repo/releases/download/v1.0.2/FocusFlow.exe'),
      ]) {
        expect(
          () =>
              selectWindowsUpdate([release], '1.0.1', WindowsPackageKind.setup),
          throwsA(isA<WindowsUpdateException>()),
        );
      }
      expect(
        () => selectWindowsUpdate([], '1.0', WindowsPackageKind.setup),
        throwsA(isA<WindowsUpdateException>()),
      );
    },
  );

  test('allows only exact HTTPS GitHub asset hosts', () {
    expect(
      isWindowsAssetRedirectAllowed(
        Uri.parse('https://release-assets.githubusercontent.com/signed?id=123'),
      ),
      isTrue,
    );
    for (final url in [
      'http://release-assets.githubusercontent.com/signed',
      'https://release-assets.githubusercontent.com:8443/signed',
      'https://name@release-assets.githubusercontent.com/signed',
      'https://release-assets.githubusercontent.com.example.org/signed',
      'https://example.org/signed',
      'https://github.com/other/repo',
    ]) {
      expect(isWindowsAssetRedirectAllowed(Uri.parse(url)), isFalse);
    }
  });

  test(
    'validates downloaded bytes and rejects altered or truncated files',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'ff-update-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/candidate.exe');
      final asset = _asset();
      await file.writeAsBytes(_content);
      await verifyWindowsUpdateFile(file, asset);
      await file.writeAsBytes(List.filled(_content.length, 42));
      await expectLater(
        verifyWindowsUpdateFile(file, asset),
        throwsA(isA<WindowsUpdateException>()),
      );
      await file.writeAsBytes(_content.take(2).toList());
      await expectLater(
        verifyWindowsUpdateFile(file, asset),
        throwsA(isA<WindowsUpdateException>()),
      );
    },
  );

  test(
    'fixed list endpoint and HTTP errors are reported, not up to date',
    () async {
      final client = _FakeClient(_FakeResponse(429, []));
      final service = WindowsUpdateService(makeClient: () => client);
      await expectLater(
        service.check('1.0.1', WindowsPackageKind.setup),
        throwsA(isA<WindowsUpdateException>()),
      );
      expect(
        client.uri.toString(),
        'https://api.github.com/repos/Zheminato/focus_flow/releases?per_page=100&page=1',
      );
    },
  );

  test('malformed API metadata reports error', () async {
    final client = _FakeClient(_FakeResponse(200, utf8.encode('{}')));
    final service = WindowsUpdateService(makeClient: () => client);
    await expectLater(
      service.check('1.0.1', WindowsPackageKind.setup),
      throwsA(isA<WindowsUpdateException>()),
    );
  });

  test('downloads the verified exact release asset', () async {
    final client = _FakeClient(_FakeResponse(200, _content));
    final service = WindowsUpdateService(makeClient: () => client);
    final asset = _asset();
    final downloaded = await service.download(asset);
    addTearDown(() => downloaded.parent.delete(recursive: true));
    expect(client.uri, asset.url);
    expect(downloaded.uri.pathSegments.last, asset.name);
    expect(await downloaded.readAsBytes(), _content);
  });

  test(
    'rejects an untrusted redirect before issuing another request',
    () async {
      final client = _FakeClient(
        _FakeResponse(302, [], 'https://example.com/unsafe'),
      );
      final service = WindowsUpdateService(makeClient: () => client);
      await expectLater(
        service.download(_asset()),
        throwsA(isA<WindowsUpdateException>()),
      );
      expect(client.requests, 1);
    },
  );

  test(
    'refuses corrupt HTTP response bytes even with expected byte length',
    () async {
      final client = _FakeClient(
        _FakeResponse(200, List.filled(_content.length, 42)),
      );
      final service = WindowsUpdateService(makeClient: () => client);
      await expectLater(
        service.download(_asset()),
        throwsA(isA<WindowsUpdateException>()),
      );
    },
  );
}

class _FakeClient implements HttpClient {
  _FakeClient(this.response);
  final _FakeResponse response;
  late Uri uri;
  int requests = 0;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requests++;
    uri = url;
    return _FakeRequest(response);
  }

  @override
  void close({bool force = false}) {}
  @override
  Duration? connectionTimeout;
  @override
  bool autoUncompress = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRequest implements HttpClientRequest {
  _FakeRequest(this.response);
  final _FakeResponse response;
  @override
  final headers = _FakeHeaders(null);
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async => response;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHeaders implements HttpHeaders {
  _FakeHeaders(this.location);
  final String? location;
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  String? value(String name) =>
      name == HttpHeaders.locationHeader ? location : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeResponse extends StreamView<List<int>>
    implements HttpClientResponse {
  _FakeResponse(this.statusCode, List<int> body, [String? location])
    : headers = _FakeHeaders(location),
      contentLength = body.length,
      super(Stream<List<int>>.value(body));

  @override
  final int statusCode;
  @override
  final int contentLength;
  @override
  final HttpHeaders headers;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
