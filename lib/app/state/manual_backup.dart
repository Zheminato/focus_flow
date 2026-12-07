import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../data/backup/backup_format.dart';
import '../../features/timer/domain/timer_state.dart';
import 'app_state.dart';
import 'appearance_backup.dart';

/// The local GUI and MCP create the same portable, credential-free document.
class ManualBackup {
  static const maxBytes = 64 * 1024 * 1024;
  static const _digestKey = 'payloadSha256';

  static Future<({String name, Uint8List bytes})> prepare(
    AppState app, {
    required Map<String, Object?>? activeTimer,
  }) async {
    final preferences = await AppearanceBackup.captureManualBackup(
      liveFocusGoalMinutes: app.focusGoalMinutes,
    );
    final document = await app.buildBackup(
      activeTimer: activeTimer,
      preferences: preferences,
    );
    final bytes = encode(document);
    return (name: BackupCodec.fileName(document.exportedAt), bytes: bytes);
  }

  static Uint8List encode(BackupDocument document) {
    final payload = document.toJson();
    final digest = _digest(payload);
    final bytes = Uint8List.fromList(
      utf8.encode(
        const JsonEncoder.withIndent('  ')
            .convert({...payload, _digestKey: digest}),
      ),
    );
    if (bytes.length > maxBytes) {
      throw const BackupException(BackupProblem.corrupt, 'backup size limit');
    }
    return bytes;
  }

  static Future<({BackupDocument document, bool checksumVerified})> read(
    Stream<Uint8List> source, {
    required bool allowR2,
  }) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in source) {
      if (bytes.length + chunk.length > maxBytes) {
        throw const BackupException(BackupProblem.corrupt, 'backup size limit');
      }
      bytes.add(chunk);
    }
    return decode(bytes.takeBytes(), allowR2: allowR2);
  }

  /// Old local backups remain readable and receive all semantic validation,
  /// but only newly generated backups have an embedded corruption checksum.
  static ({BackupDocument document, bool checksumVerified}) decode(
    Uint8List bytes, {
    required bool allowR2,
  }) {
    if (bytes.length > maxBytes) {
      throw const BackupException(BackupProblem.corrupt, 'backup size limit');
    }
    String text;
    Object? raw;
    try {
      text = utf8.decode(bytes);
      if (text.startsWith('\uFEFF')) text = text.substring(1);
      raw = jsonDecode(text);
    } on FormatException {
      throw const BackupException(BackupProblem.invalid, 'invalid UTF-8/JSON');
    }
    final hasChecksum =
        raw is Map<String, Object?> && raw.containsKey(_digestKey);
    if (hasChecksum) {
      final payload = Map<String, Object?>.of(raw);
      final checksum = payload.remove(_digestKey);
      if (checksum is! String || checksum != _digest(payload)) {
        throw const BackupException(BackupProblem.corrupt, 'checksum mismatch');
      }
    }
    final document = BackupCodec.decode(text, allowR2: allowR2);
    AppearanceBackup.validateManualRestore(document.preferences);
    final timer = document.timer;
    if (timer != null) {
      try {
        if (TimerState.fromJson(timer) == null) {
          throw const FormatException('invalid active timer');
        }
      } on Object {
        throw const BackupException(
          BackupProblem.corrupt,
          'invalid active timer',
        );
      }
    }
    return (document: document, checksumVerified: hasChecksum);
  }

  static String _digest(Map<String, Object?> data) =>
      sha256.convert(utf8.encode(jsonEncode(_canonical(data)))).toString();

  static Object? _canonical(Object? value) => switch (value) {
    Map<String, Object?> m => {
      for (final key in m.keys.toList()..sort()) key: _canonical(m[key]),
    },
    List<Object?> l => l.map(_canonical).toList(growable: false),
    _ => value,
  };
}
