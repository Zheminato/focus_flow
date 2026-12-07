import 'package:flutter/services.dart';

import '../copy/app_copy_style.dart';

/// 一套「桌面品牌」：桌面显示的名称 + 图标 + 对应的 Launcher 组件。
///
/// 这是名称与图标映射的唯一配置点：
/// - 名称与 `android/app/src/main/res/values/strings.xml` 里的字符串一致；
/// - 图标指向 `mipmap` 资源（adapter 图标在 `mipmap-anydpi-v26`）；
/// - [alias] 是 `AndroidManifest.xml` 里 `activity-alias` 的相对类名。
///
/// 应用内展示（设置页 / 关于页的品牌卡）也用这里的 [launcherName] 与
/// [markAsset]：桌面叫什么、应用里就显示什么，不会出现「桌面叫坐看云起时、
/// 设置页写着专注不了一点」这种自相矛盾的情况。
enum LauncherBrand {
  /// 简约理性：坐看云起时
  serene(
    alias: '.LauncherSerene',
    launcherName: '坐看云起时',
    iconMipmap: 'ic_serene',
    markAsset: 'assets/branding/app_icon_serene_mark.png',
    markAssetDark: 'assets/branding/app_icon_serene_mark_dark.png',
  ),

  /// 摆烂文学：专注不了一点（保留原有番茄图标）
  lazy(
    alias: '.LauncherLazy',
    launcherName: '专注不了一点',
    iconMipmap: 'ic_launcher',
    markAsset: 'assets/branding/app_icon_mark.png',
  );

  const LauncherBrand({
    required this.alias,
    required this.launcherName,
    required this.iconMipmap,
    required this.markAsset,
    this.markAssetDark,
  });

  /// Manifest 里的 activity-alias 类名（相对包名）
  final String alias;

  /// 桌面 / 应用列表显示的名称
  final String launcherName;

  /// 图标资源名（不含 `@mipmap/`）
  final String iconMipmap;

  /// 应用内展示用的小 Logo（透明背景，见 [BrandMark]）
  final String markAsset;

  /// 深色模式专用 Logo；为空表示深色下也用 [markAsset]
  final String? markAssetDark;

  /// 深色模式下的 Logo：线稿图标在深色底上要换成浅色版，
  /// 彩色图标（番茄）两边通用。
  String markAssetFor(Brightness brightness) {
    if (brightness == Brightness.dark && markAssetDark != null) {
      return markAssetDark!;
    }
    return markAsset;
  }

  /// 文案风格对应的桌面品牌
  static LauncherBrand forStyle(AppCopyStyle style) {
    return switch (style) {
      AppCopyStyle.minimal => LauncherBrand.serene,
      AppCopyStyle.lazy => LauncherBrand.lazy,
    };
  }

  /// 从 alias 还原（原生侧回传的值）
  static LauncherBrand? fromAlias(String? alias) {
    for (final LauncherBrand brand in LauncherBrand.values) {
      if (brand.alias == alias) {
        return brand;
      }
    }
    return null;
  }
}

/// 与原生侧通信的通道名。
const String kLauncherChannelName = 'focus_flow/launcher';

/// 切换 Android 桌面入口的服务。
///
/// 设计要点：
/// - 所有系统调用都在原生侧完成，Dart 只表达「想切到哪一套」；
/// - 切换失败不抛异常，返回 false 由设置页给出提示（应用内文案已经变了，
///   桌面图标可能要等 Launcher 刷新，不能误报成「切换失败」）；
/// - [sync] 用于启动时自检：桌面状态和保存的风格不一致时自动修回来。
class LauncherBrandService {
  LauncherBrandService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(kLauncherChannelName);

  final MethodChannel _channel;

  /// 当前生效的桌面入口；无法判断时返回 null
  Future<LauncherBrand?> current() async {
    try {
      final String? alias = await _channel.invokeMethod<String>('currentBrand');
      return LauncherBrand.fromAlias(alias);
    } catch (_) {
      // 非 Android 平台、或原生侧还没注册通道
      return null;
    }
  }

  /// 切换到指定桌面入口
  ///
  /// [relaunch] 仅用于确实需要重开任务的 ROM 兼容路径。V1.0.0 起最近任务
  /// 名称/图标由原生 TaskDescription 即时更新，默认不再重开界面，避免切品牌
  /// 时闪回桌面或打断计时。
  Future<bool> apply(LauncherBrand brand, {bool relaunch = false}) async {
    try {
      final bool? ok = await _channel.invokeMethod<bool>(
        'applyBrand',
        <String, Object?>{'alias': brand.alias, 'relaunch': relaunch},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 让桌面入口与文案风格保持一致（启动时调用，幂等）
  ///
  /// 已经一致就不动系统状态：避免每次启动都去改一次组件，
  /// 也避免部分 Launcher 因为组件变动而反复刷新图标。
  Future<bool> sync(AppCopyStyle style) async {
    final LauncherBrand desired = LauncherBrand.forStyle(style);
    final LauncherBrand? active = await current();
    if (active == desired) {
      return true;
    }
    return apply(desired, relaunch: false);
  }
}
