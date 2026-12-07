import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

typedef BackupExportReceipt = ({String path, int bytes, String sha256});

/// The native picker returns a path without truncating it. The exporter stages
/// and flushes bytes in the same destination directory first, then publishes
/// the completed file via a same-filesystem rename.
final class BackupFileWriter {
  const BackupFileWriter();

  static const MethodChannel _destination = MethodChannel(
    'focus_flow/backup_destination',
  );

  Future<Uri?> exportWindows(String proposedName, Uint8List bytes) async {
    final path = await _destination.invokeMethod<String>(
      'chooseJsonDestination',
      proposedName,
    );
    if (path == null) return null;
    final target = File(path);
    await writeToChosenFile(target, bytes);
    return target.uri;
  }

  /// Only the application supplies [proposedName] and only the local picker
  /// supplies [chosenDirectory]. MCP cannot pass filesystem paths.
  Future<BackupExportReceipt> writeNewInChosenWindowsDirectory(
    String chosenDirectory,
    String proposedName,
    Uint8List bytes,
  ) async {
    final safeName = RegExp(
      r'^FocusFlow_Backup_\d{4}-\d{2}-\d{2}\.focusflow\.json$',
    );
    if (!safeName.hasMatch(proposedName)) {
      throw const FormatException('Invalid backup name.');
    }
    final directory = Directory(chosenDirectory);
    if (!await directory.exists()) {
      throw const FormatException('Choose an existing local backup folder.');
    }
    final resolved = Directory(await directory.resolveSymbolicLinks());
    // Reject UNC/device namespaces and volume roots. The OS folder selector
    // is the only source of authority; this is an additional scope check.
    if (!RegExp(r'^[A-Za-z]:[\\/][^\\/]').hasMatch(resolved.path)) {
      throw const FormatException('Choose a subfolder on a local drive.');
    }
    final target = File.fromUri(resolved.uri.resolve(proposedName));
    final digest = sha256.convert(bytes).toString();
    final staging = await resolved.createTemp('.focusflow-backup-');
    final temporary = File.fromUri(staging.uri.resolve('backup.pending'));
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      final published = await _destination.invokeMethod<bool>(
        'publishNewBackup',
        [temporary.path, target.path],
      );
      if (published != true) {
        throw const FormatException(
          'A backup with this name already exists or the folder is not writable; no file was replaced.',
        );
      }
      final savedSize = await target.length();
      final savedDigest = (await sha256.bind(target.openRead()).first)
          .toString();
      if (savedSize != bytes.length || savedDigest != digest) {
        throw const FormatException(
          'The exported backup could not be verified.',
        );
      }
      return (path: target.path, bytes: savedSize, sha256: savedDigest);
    } finally {
      if (await temporary.exists()) await temporary.delete();
      await staging.delete();
    }
  }

  Future<void> writeToChosenFile(File target, Uint8List bytes) async {
    final parent = target.absolute.parent;
    final staging = await parent.createTemp('.focusflow-backup-');
    final temporary = File.fromUri(staging.uri.resolve('backup.pending'));
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(target.absolute.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
      await staging.delete();
    }
  }
}
