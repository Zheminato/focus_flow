import 'dart:math';

/// 跨设备稳定且碰撞概率极低的 ID（RFC 4122 v4 格式，无额外依赖）。
String randomId([String prefix = '']) {
  final Random random = Random.secure();
  final List<int> bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final String hex = bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
  final String uuid = '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  return prefix.isEmpty ? uuid : '${prefix}_$uuid';
}
