import 'dart:convert';
import 'dart:io';

import 'package:focus_flow/features/mcp/local_task_mcp.dart';

Future<void> main() async {
  final client = HttpClient()
    ..findProxy = ((_) => 'DIRECT')
    ..connectionTimeout = const Duration(seconds: 3);
  try {
    await for (final line
        in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.trim().isEmpty) continue;
      Object? value;
      try {
        value = jsonDecode(line);
      } catch (_) {
        _error(null, -32700, 'Invalid JSON');
        continue;
      }
      if (value is! Map) {
        _error(null, -32600, 'Invalid request');
        continue;
      }
      final id = value['id'];
      try {
        final path = Platform.environment['FOCUSFLOW_MCP_TOKEN_FILE'];
        if (path == null || path.isEmpty) {
          throw const FormatException('FOCUSFLOW_MCP_TOKEN_FILE is not set');
        }
        final token = (await File(path).readAsString()).trim();
        if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(token)) {
          throw const FormatException('Invalid token');
        }
        final request = await client.postUrl(
          Uri.http(
            '127.0.0.1:${LocalTaskMcp.port}',
            LocalTaskMcp.path,
          ),
        );
        final encoded = utf8.encode(line);
        request.headers.contentType = ContentType.json;
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        request.headers.set(
          HttpHeaders.acceptHeader,
          'application/json, text/event-stream',
        );
        request.contentLength = encoded.length;
        request.add(encoded);
        final response = await request.close().timeout(
          const Duration(seconds: 75),
        );
        final body = await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 75));
        if (response.statusCode == HttpStatus.ok && body.isNotEmpty) {
          stdout.writeln(body);
          await stdout.flush();
        } else if (response.statusCode != HttpStatus.accepted &&
            value.containsKey('id')) {
          _error(
            id,
            -32000,
            'FocusFlow MCP is not available. Open FocusFlow with MCP enabled.',
          );
        }
      } catch (_) {
        if (value.containsKey('id')) {
          _error(
            id,
            -32000,
            'FocusFlow MCP is not available. Open FocusFlow with MCP enabled.',
          );
        }
      }
    }
  } finally {
    client.close(force: true);
  }
}

void _error(Object? id, int code, String message) => stdout.writeln(
  jsonEncode({
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  }),
);
