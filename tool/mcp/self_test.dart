import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:focus_flow/features/mcp/local_task_mcp.dart';

void require(bool checked, String what) {
  if (!checked) throw StateError(what);
}

Future<void> main() async {
  final directory = await Directory.systemTemp.createTemp(
    'focusflow-mcp-test-',
  );
  final token = List.generate(
    32,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  final tokenFile = await File(
    '${directory.path}${Platform.pathSeparator}test.token',
  ).writeAsString(token);
  final tasks = <Map<String, Object?>>[];
  final bridge = await LocalTaskMcp.start(
    token: token,
    list: (includeCompleted, limit) => tasks.take(limit).toList(),
    create: (title, tag) async {
      tasks.add({'id': 'fake-id', 'title': title, 'tag': tag});
      return 'fake-id';
    },
    listenPort: 0,
  );
  final uri = Uri.http('127.0.0.1:${bridge.server.port}', '/mcp');
  final client = HttpClient()..findProxy = ((_) => 'DIRECT');
  Future<HttpClientResponse> testHttp({String? origin}) async {
    final request = await client.postUrl(uri);
    request.headers.contentType = ContentType.json;
    if (origin != null) {
      request.headers.set('origin', origin);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    request.write('{}');
    return request.close();
  }

  Process? child;
  try {
    final unauthorized = await testHttp();
    require(
      unauthorized.statusCode == 401,
      'unauthenticated requests rejected',
    );
    await unauthorized.drain<void>();
    final crossOrigin = await testHttp(origin: 'https://example.invalid');
    require(crossOrigin.statusCode == 403, 'browser-origin requests rejected');
    await crossOrigin.drain<void>();

    child = await Process.start(
      Platform.resolvedExecutable,
      [Platform.script.resolve('focusflow_stdio.dart').toFilePath()],
      environment: {
        'FOCUSFLOW_MCP_TOKEN_FILE': tokenFile.path,
        'FOCUSFLOW_MCP_TEST_PORT': bridge.server.port.toString(),
      },
    );
    final lines = StreamIterator<String>(
      child.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    var nextId = 1;
    Future<Map<String, dynamic>> call(String method, [Object? params]) async {
      final id = nextId++;
      child!.stdin.writeln(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': id,
          'method': method,
          'params': ?params,
        }),
      );
      await child.stdin.flush();
      require(
        await lines.moveNext().timeout(const Duration(seconds: 15)),
        'missing MCP response',
      );
      final response = jsonDecode(lines.current) as Map<String, dynamic>;
      require(response['id'] == id, 'client received matching response id');
      return response;
    }

    final init = await call('initialize', {'protocolVersion': '2025-06-18'});
    require(
      init['result']['serverInfo']['name'] == 'focusflow-local',
      'server initialized',
    );
    child.stdin.writeln(
      '{"jsonrpc":"2.0","method":"notifications/initialized"}',
    );
    final list = await call('tools/list');
    require(list['result']['tools'].length == 2, 'expected tools');
    final invalid = await call('tools/call', {
      'name': 'create_task',
      'arguments': {'title': '  '},
    });
    require(
      invalid['result']['isError'] == true && tasks.isEmpty,
      'empty create refused',
    );
    final added = await call('tools/call', {
      'name': 'create_task',
      'arguments': {'title': '模拟待办', 'tag': '自测'},
    });
    require(
      added['result']['content'][0]['text'].toString().contains('fake-id'),
      'returned created task',
    );
    final read = await call('tools/call', {
      'name': 'list_tasks',
      'arguments': {'limit': 1},
    });
    require(
      read['result']['content'][0]['text'].toString().contains('模拟待办'),
      'read created task',
    );
    await child.stdin.close();
    require(
      await child.exitCode.timeout(const Duration(seconds: 5)) == 0,
      'stdio client exited',
    );
    await lines.cancel();
    stdout.writeln(
      'PASS authenticated MCP initialize/list/create/read and unauthenticated/origin denial',
    );
  } finally {
    child?.kill();
    client.close(force: true);
    await bridge.server.close(force: true);
    await directory.delete(recursive: true);
  }
}
