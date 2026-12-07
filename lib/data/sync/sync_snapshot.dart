import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../database/database_schema.dart';

/// 一条可同步实体。payload 为 null 且 deleted=true 表示 tombstone。
class SyncEntity {
  const SyncEntity({
    required this.kind,
    required this.id,
    required this.rev,
    required this.updatedAt,
    required this.deleted,
    required this.origin,
    required this.payload,
  });

  final String kind;
  final String id;
  final int rev;
  final DateTime updatedAt;
  final bool deleted;
  final String origin;
  final Map<String, Object?>? payload;

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind,
    'id': id,
    'rev': rev,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'deleted': deleted,
    'origin': origin,
    'payload': payload,
  };

  static SyncEntity? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String? kind = raw['kind'] as String?;
    final String? id = raw['id'] as String?;
    final int? rev = raw['rev'] as int?;
    final DateTime? at = raw['updatedAt'] is String
        ? DateTime.tryParse(raw['updatedAt'] as String)
        : null;
    if (kind == null ||
        kind.isEmpty ||
        id == null ||
        id.isEmpty ||
        rev == null ||
        rev < 1 ||
        at == null ||
        raw['deleted'] is! bool) {
      return null;
    }
    final Object? payload = raw['payload'];
    if (raw['deleted'] == true && payload != null) return null;
    if (raw['deleted'] == false && payload is! Map) return null;
    return SyncEntity(
      kind: kind,
      id: id,
      rev: rev,
      updatedAt: at,
      deleted: raw['deleted'] as bool,
      origin: raw['origin'] as String? ?? '',
      payload: payload is Map
          ? payload.map<String, Object?>(
              (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
            )
          : null,
    );
  }
}

/// 每台设备独立发布的快照；绝不覆盖其他设备的文件。
class SyncSnapshot {
  const SyncSnapshot({
    required this.deviceId,
    required this.deviceName,
    required this.sequence,
    required this.exportedAt,
    required this.entities,
    this.preferences = const <String, Object?>{},
    this.wireVersion = 1,
  });

  final String deviceId;
  final String deviceName;
  final int sequence;
  final DateTime exportedAt;
  final List<SyncEntity> entities;
  final Map<String, Object?> preferences;
  final int wireVersion;

  Map<String, Object?> _baseJson() => <String, Object?>{
    'format': 'focusflow.sync',
    'formatVersion': wireVersion,
    'schemaVersion': kDatabaseVersion,
    'deviceId': deviceId,
    'deviceName': deviceName,
    'sequence': sequence,
    'exportedAt': exportedAt.toUtc().toIso8601String(),
    'entities': <Object?>[for (final SyncEntity e in entities) e.toJson()],
    'preferences': preferences,
  };

  String get checksum =>
      sha256.convert(utf8.encode(jsonEncode(_baseJson()))).toString();

  Map<String, Object?> toJson() => <String, Object?>{
    ..._baseJson(),
    'checksum': checksum,
  };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  static SyncSnapshot decode(String raw, {int expectedWireVersion = 1}) {
    final Object? value;
    try {
      value = jsonDecode(raw);
    } catch (_) {
      throw const FormatException('不是合法的 JSON');
    }
    if (value is! Map || value['format'] != 'focusflow.sync') {
      throw const FormatException('不是 FocusFlow 同步快照');
    }
    if ((expectedWireVersion != 1 && expectedWireVersion != 2) ||
        value['formatVersion'] != expectedWireVersion ||
        value['schemaVersion'] is! int ||
        (value['schemaVersion'] as int) > kDatabaseVersion) {
      throw const FormatException('快照版本不兼容');
    }
    final String? deviceId = value['deviceId'] as String?;
    final int? sequence = value['sequence'] as int?;
    final DateTime? at = value['exportedAt'] is String
        ? DateTime.tryParse(value['exportedAt'] as String)
        : null;
    if (deviceId == null ||
        deviceId.isEmpty ||
        sequence == null ||
        sequence < 1 ||
        at == null) {
      throw const FormatException('快照头部不完整');
    }
    if (value['entities'] is! List)
      throw const FormatException('entities 不是数组');
    final List<SyncEntity> entities = <SyncEntity>[];
    final Set<String> keys = <String>{};
    for (final Object? item in value['entities'] as List) {
      final SyncEntity? entity = SyncEntity.fromJson(item);
      if (entity == null || !keys.add('${entity.kind}:${entity.id}')) {
        throw const FormatException('实体字段不完整或重复');
      }
      entities.add(entity);
    }
    // 校验值只用于发现传输损坏，不作为安全签名。
    final Map<String, Object?> copy = value.map<String, Object?>(
      (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
    );
    final String? expected = copy.remove('checksum') as String?;
    final String actual = sha256
        .convert(utf8.encode(jsonEncode(copy)))
        .toString();
    if ((expectedWireVersion == 2 && expected == null) ||
        (expected != null && expected != actual)) {
      throw const FormatException('快照校验值不匹配');
    }
    return SyncSnapshot(
      wireVersion: expectedWireVersion,
      deviceId: deviceId,
      deviceName: value['deviceName'] as String? ?? deviceId,
      sequence: sequence,
      exportedAt: at,
      entities: entities,
      preferences: value['preferences'] is Map
          ? (value['preferences'] as Map).map<String, Object?>(
              (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
            )
          : const <String, Object?>{},
    );
  }
}
