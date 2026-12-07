/// 首次安装写入的示例内容标识。
///
/// 只在这里定义一次：Seeder 用它生成数据，界面用它判断「这条是不是示例」。
/// 用固定 id 而不是新增数据库字段，有两个好处：
/// - 不需要为了一个展示标记改表结构，旧库升级零风险；
/// - 用户改名之后仍然认得出它是示例，角标不会莫名消失。
class SampleContent {
  const SampleContent._();

  static const String groupId = 'sample_group_study';
  static const String previewTaskId = 'sample_task_preview';
  static const String focusTaskId = 'sample_task_focus';
  static const String reviewTaskId = 'sample_task_review';

  /// 示例计时项 id 前缀
  static const String taskPrefix = 'sample_task_';

  /// 示例计时集 id 前缀
  static const String groupPrefix = 'sample_group_';

  static bool isTaskId(String id) => id.startsWith(taskPrefix);

  static bool isGroupId(String id) => id.startsWith(groupPrefix);

  /// 示例计时集里的成员顺序（同一项重复出现也是允许的）
  static const List<String> groupTaskIds = <String>[
    previewTaskId,
    focusTaskId,
    reviewTaskId,
  ];
}
