/// 应用文案风格。
///
/// 新增第三套风格时，只需要：
/// 1. 在这里加一个枚举值；
/// 2. 新建一份 `AppCopy` 子类实现；
/// 3. 在 [AppCopyRegistry]（copy_provider.dart）里注册。
///
/// 页面代码不需要任何改动。
enum AppCopyStyle {
  /// 简约理性：原始文案，克制、干净、不打扰
  minimal('minimal'),

  /// 摆烂文学：自嘲、调侃，但功能含义完全一致
  lazy('lazy');

  const AppCopyStyle(this.storageValue);

  /// 本地持久化时写入的字符串（不要随意改动，会影响老用户的设置）
  final String storageValue;

  /// 从本地存储读取，非法值回退到 [AppCopyStyle.minimal]
  static AppCopyStyle fromStorage(String? value) {
    for (final AppCopyStyle style in AppCopyStyle.values) {
      if (style.storageValue == value) {
        return style;
      }
    }
    return AppCopyStyle.minimal;
  }
}
