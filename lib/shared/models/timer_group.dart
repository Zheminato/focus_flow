import '../../shared/utils/time_compat.dart';
/// 计时集：把多个计时项按顺序串起来，一次开始就连着往下跑。
///
/// 与待办的关系是「引用」而不是「包含」：这里只存 id 与顺序，
/// 计时项本身的标题和计时配置仍归 `TaskItem` 所有。
/// 好处是改一个计时项的时长，所有引用它的计时集同时更新；
/// 代价是计时项被删除后这里会出现悬空 id，读取时过滤掉即可。
///
/// V0.6.0 起 [taskIds] **允许重复**：同一项可以在一次连续执行里出现多次
/// （例如同一段 25 分钟专注连着做两轮）。顺序即列表顺序，重复项不是脏数据。
class TimerGroup {
  const TimerGroup({
    required this.id,
    required this.title,
    required this.createdAt,
    this.taskIds = const <String>[],
  });

  final String id;
  final String title;

  /// 执行顺序就是列表顺序
  final List<String> taskIds;

  final DateTime createdAt;

  bool get isEmpty => taskIds.isEmpty;

  int get length => taskIds.length;

  TimerGroup copyWith({
    String? title,
    List<String>? taskIds,
  }) {
    return TimerGroup(
      id: id,
      title: title ?? this.title,
      taskIds: taskIds ?? this.taskIds,
      createdAt: createdAt,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'title': title,
    'taskIds': taskIds,
    'createdAt': createdAt.toUtc().toIso8601String(),
  };

  /// 坏数据返回 null，由仓储跳过这一条
  static TimerGroup? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final Object? id = json['id'];
    final Object? title = json['title'];
    if (id is! String || id.isEmpty || title is! String) {
      return null;
    }
    final DateTime? createdAt = _dateOrNull(json['createdAt']);
    if (createdAt == null) {
      return null;
    }
    return TimerGroup(
      id: id,
      title: title,
      taskIds: _stringList(json['taskIds']),
      createdAt: createdAt,
    );
  }

  static DateTime? _dateOrNull(Object? value) {
    if (value is! String || value.isEmpty) {
      return null;
    }
    return parseCompatDateTime(value);
  }

  /// 只保留非空字符串，顺序保留；**不去重**（同一项可以重复执行）
  static List<String> _stringList(Object? value) {
    if (value is! List) {
      return const <String>[];
    }
    final List<String> result = <String>[];
    for (final Object? item in value) {
      if (item is String && item.isNotEmpty) {
        result.add(item);
      }
    }
    return result;
  }
}
