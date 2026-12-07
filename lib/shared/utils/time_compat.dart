/// 跨设备时间兼容。
///
/// V1.0.0 起写出 UTC ISO 8601；V0.6.0 及更早的字符串没有时区，按原设备
/// 本地墙钟时间解释。带时区的值先解析再转当前设备本地，显示不会整体偏移。
DateTime? parseCompatDateTime(Object? value) {
  if (value is int) {
    return DateTime.fromMillisecondsSinceEpoch(value);
  }
  if (value is! String || value.isEmpty) {
    return null;
  }
  final DateTime? parsed = DateTime.tryParse(value);
  return parsed?.toLocal();
}
