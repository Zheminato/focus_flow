/// 品牌常量：全应用唯一的品牌信息来源。
///
/// 改名字、改版本号、换 Logo 都只改这里。
class AppBranding {
  const AppBranding._();

  /// 中文名称（Android 桌面 / 应用列表显示同名，见 res/values/strings.xml）
  static const String nameCn = '专注不了一点';

  /// 英文品牌名（应用内部使用）
  static const String nameEn = 'FocusFlow';

  /// Slogan
  static const String slogan = '专注不了一点——但待办还是得记';

  /// 版本号，与 pubspec.yaml 的 version 保持一致
  static const String version = '1.1.1';

  /// Build 号，与 pubspec.yaml 版本号里 `+` 后面那段一致
  static const String buildNumber = '10';

  /// 完整的版本串：1.1.1+10
  static const String fullVersion = '1.1.1+10';

  /// 应用内展示用的 Logo（透明背景，由 tool/generate_brand_assets.py 生成）
  static const String logoAsset = 'assets/branding/app_icon_mark.png';

  /// Android applicationId / namespace
  static const String androidPackage = 'com.cantfocus.mobile';
}
