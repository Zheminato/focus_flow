import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/mcp/local_mcp_settings.dart';
import 'package:focus_flow/features/mcp/local_task_mcp.dart';

class FakeLocalStore implements LocalMcpSettingsStore {
  bool? preference;
  String? token;
  bool failRead = false;
  bool failSave = false;
  bool failCredential = false;
  int generated = 0;

  @override
  Future<bool?> readPreference() async {
    if (failRead) throw const FormatException('preference');
    return preference;
  }

  @override
  Future<void> savePreference(bool value) async {
    if (failSave) throw const FileSystemException('save');
    preference = value;
    failRead = false;
  }

  @override
  Future<String> prepareCredential({required bool generate}) async {
    if (failCredential) throw const FormatException('credential');
    if (token == null && generate) {
      token = 'a' * 64;
      generated++;
    }
    return token ?? (throw const FormatException('missing'));
  }

  @override
  Future<void> releaseCredential() async {}
}

void main() {
  late FakeLocalStore store;
  LocalMcpSettingsController? controller;
  LocalTaskMcp? socket;
  bool occupy = false;

  LocalMcpSettingsController makeController() {
    return LocalMcpSettingsController(store, (token) async {
      if (occupy) throw const SocketException('port in use');
      final bridge = await LocalTaskMcp.start(
        token: token,
        listenPort: 0,
        list: (_, _) => [],
        create: (_, _) async => throw StateError('No test writes expected'),
      );
      socket = bridge;
      return () async {
        await bridge.close();
        socket = null;
      };
    });
  }

  setUp(() {
    store = FakeLocalStore();
    occupy = false;
    controller = null;
    socket = null;
  });

  tearDown(() async {
    final bridge = socket;
    if (bridge != null) await bridge.close();
    controller?.dispose();
  });

  test('normal start defaults off without creating a token', () async {
    final c = controller = makeController();
    await c.initialize(legacyShortcut: false);
    expect(c.status, LocalMcpStatus.off);
    expect(c.enabled, isFalse);
    expect(socket, isNull);
    expect(store.preference, isNull);
    expect(store.generated, 0);
  });

  test(
    'explicit enable binds, persists and reuses the token next run',
    () async {
      final c = controller = makeController();
      await c.initialize(legacyShortcut: false);
      await c.setEnabled(true);
      expect(c.status, LocalMcpStatus.running);
      expect(c.enabled, isTrue);
      expect(store.generated, 1);
      expect(store.preference, isTrue);
      final bridge = socket!;
      expect(bridge.server.address.address, '127.0.0.1');
      final client = HttpClient();
      try {
        final host = InternetAddress.loopbackIPv4.address;
        final request = await client.postUrl(
          Uri.http('$host:${bridge.server.port}', LocalTaskMcp.path),
        );
        request.headers.contentType = ContentType.json;
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${store.token}',
        );
        request.write('{"jsonrpc":"2.0","id":1,"method":"ping"}');
        final response = await request.close();
        expect(response.statusCode, HttpStatus.ok);
        await response.drain<void>();
      } finally {
        client.close(force: true);
      }
      await bridge
          .close(); // Simulate process exit, without toggling the setting.
      c.dispose();
      final reopened = controller = makeController();
      await reopened.initialize(legacyShortcut: false);
      expect(reopened.listening, isTrue);
      expect(store.generated, 1);
    },
  );

  test(
    'legacy opt-in is temporary; save off overrides legacy shortcut',
    () async {
      store.token = 'b' * 64;
      final c = controller = makeController();
      await c.initialize(legacyShortcut: true);
      expect(c.usingLegacyShortcut, isTrue);
      expect(c.listening, isTrue);
      expect(store.preference, isNull);
      final port = socket!.server.port;
      await c.setEnabled(false);
      expect(store.preference, isFalse);
      expect(c.listening, isFalse);
      // Another listener can immediately take the same port.
      final replacement = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        port,
      );
      await replacement.close();
      expect(store.token, 'b' * 64);
      c.dispose();
      final reopened = controller = makeController();
      await reopened.initialize(legacyShortcut: true);
      expect(reopened.enabled, isFalse);
      expect(socket, isNull);
    },
  );

  test('bind failure persists desired state and safe retry recovers', () async {
    occupy = true;
    final c = controller = makeController();
    await c.initialize(legacyShortcut: false);
    await c.setEnabled(true);
    expect(c.status, LocalMcpStatus.listenerUnavailable);
    expect(c.listening, isFalse);
    expect(store.preference, isTrue);
    occupy = false;
    await c.retry();
    expect(c.status, LocalMcpStatus.running);
    expect(store.generated, 1);
  });

  test(
    'missing credential on start fails closed; user retry provisions once',
    () async {
      store.preference = true;
      final c = controller = makeController();
      await c.initialize(legacyShortcut: false);
      expect(c.status, LocalMcpStatus.credentialUnavailable);
      expect(c.listening, isFalse);
      expect(store.generated, 0);
      await c.retry();
      expect(c.listening, isTrue);
      expect(store.generated, 1);
    },
  );

  test('invalid credentials are never bypassed or overwritten', () async {
    store.failCredential = true;
    store.token = 'bad token';
    final c = controller = makeController();
    await c.initialize(legacyShortcut: true);
    expect(c.status, LocalMcpStatus.credentialUnavailable);
    await c.setEnabled(true);
    expect(c.listening, isFalse);
    expect(store.generated, 0);
    expect(store.token, 'bad token');
  });

  test('bad saved preference is fail closed even with legacy opt-in', () async {
    store.failRead = true;
    store.token = 'a' * 64;
    final c = controller = makeController();
    await c.initialize(legacyShortcut: true);
    expect(c.status, LocalMcpStatus.preferenceUnavailable);
    expect(c.listening, isFalse);
    await c.setEnabled(true);
    expect(c.listening, isTrue);
  });

  test('disable disconnects now even when saving the change fails', () async {
    final c = controller = makeController();
    await c.initialize(legacyShortcut: false);
    await c.setEnabled(true);
    store.failSave = true;
    await c.setEnabled(false);
    expect(socket, isNull);
    expect(c.status, LocalMcpStatus.preferenceUnavailable);
    expect(c.enabled, isTrue); // Reflects persisted intent, not runtime.
    expect(c.listening, isFalse);
    store.failSave = false;
    await c.setEnabled(false);
    expect(c.status, LocalMcpStatus.off);
    expect(store.preference, isFalse);
  });
}
