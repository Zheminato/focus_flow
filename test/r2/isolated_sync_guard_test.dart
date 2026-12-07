import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/sync/http_webdav_transport.dart';
import 'package:focus_flow/data/sync/webdav_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'isolated credential APIs never call native credential storage',
    () async {
      const channel = MethodChannel('fixture/isolated-credential-check');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (_) async {
        calls++;
        return 'never read';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = WebDavConfigStore(channel: channel, isolated: true);
      await store.clearPassword();
      expect(await store.password(), isNull);
      expect(await store.savePassword('synthetic-only'), isTrue);
      expect(
        await WebDavConfigStore(channel: channel, isolated: true).password(),
        'synthetic-only',
      );
      await store.clearPassword();
      expect(await store.password(), isNull);
      expect(calls, 0);
    },
  );

  test('isolated transport accepts only direct literal loopback', () async {
    const config = WebDavConfig(
      deviceId: 'fixture',
      deviceName: 'Fixture',
      username: 'test',
    );
    for (final url in [
      'https://example.invalid/dav',
      'http://localhost/dav',
      'http://user@127.0.0.1:8000/',
      'http://[::ffff:127.0.0.1]/',
    ]) {
      await expectLater(
        createHttpWebDavTransport(
          config.copyWith(serverUrl: url),
          'synthetic',
          isolated: true,
        ),
        throwsA(isA<FormatException>()),
      );
    }
    final local = await createHttpWebDavTransport(
      config.copyWith(
        serverUrl: 'http://127.0.0.1:8123/dav',
        allowInsecureHttp: true,
      ),
      'synthetic',
      isolated: true,
    );
    await local.dispose();
  });
}
