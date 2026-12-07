import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focus_flow/app/branding/launcher_brand.dart';
import 'package:focus_flow/app/copy/app_copy_style.dart';
import 'package:focus_flow/app/state/theme_controller.dart';
import 'package:focus_flow/app/theme/app_palette.dart';
import 'package:focus_flow/app/theme/app_theme.dart';
import 'package:focus_flow/app/theme/theme_preset.dart';

/// 个性化：主题配色与桌面品牌。
///
/// 这两块都有「保存下来的值可能来自老版本 / 被外部改坏」的风险，
/// 因此除了正常路径，也要测非法值回落。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('配色预设', () {
    test('六个预设的主色互不相同', () {
      final Set<int> seeds =
          ThemePreset.values.map((ThemePreset p) => p.seed.toARGB32()).toSet();
      expect(ThemePreset.values.length, 6);
      expect(seeds.length, 6);
    });

    test('存储值稳定，非法值回落到默认的天青', () {
      expect(ThemePreset.fromStorage('serene'), ThemePreset.serene);
      expect(ThemePreset.fromStorage('wisteria'), ThemePreset.wisteria);
      expect(ThemePreset.fromStorage('不存在的配色'), ThemePreset.sky);
      expect(ThemePreset.fromStorage(null), ThemePreset.sky);
      // 存储值改动会让老用户的设置丢失，这里钉住它们
      expect(
        ThemePreset.values.map((ThemePreset p) => p.storageValue).toList(),
        <String>['serene', 'mint', 'sky', 'apricot', 'wisteria', 'graphite'],
      );
    });
  });

  group('主题控制器', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('默认是跟随系统 + 天青', () async {
      final ThemeController controller = ThemeController();
      addTearDown(controller.dispose);
      await controller.load();

      expect(controller.mode, ThemeMode.system);
      expect(controller.preset, ThemePreset.sky);
      expect(controller.useCustom, isFalse);
      expect(controller.seedColor, ThemePreset.sky.seed);
    });

    test('切换预设会退出自定义颜色', () async {
      final ThemeController controller = ThemeController();
      addTearDown(controller.dispose);
      controller.setCustomColor(const Color(0xFF345678));
      expect(controller.useCustom, isTrue);
      expect(controller.seedColor, const Color(0xFF345678));

      controller.setPreset(ThemePreset.sky);
      expect(controller.useCustom, isFalse);
      expect(controller.seedColor, ThemePreset.sky.seed);
    });

    test('明暗模式与配色互不影响，并且都能存下来', () async {
      final ThemeController controller = ThemeController();
      addTearDown(controller.dispose);
      controller.setMode(ThemeMode.dark);
      controller.setPreset(ThemePreset.apricot);
      controller.setCustomColor(const Color(0xFF101010));
      expect(controller.isDark, isTrue);
      // _persist 是「先响应界面、再异步落盘」，这里等一下写入完成
      await pumpEventQueue();

      final ThemeController reloaded = ThemeController();
      addTearDown(reloaded.dispose);
      await reloaded.load();
      expect(reloaded.mode, ThemeMode.dark);
      expect(reloaded.preset, ThemePreset.apricot);
      expect(reloaded.useCustom, isTrue);
      expect(reloaded.seedColor, const Color(0xFF101010));
    });

    test('toggle 在当前亮度上取反', () {
      final ThemeController controller = ThemeController();
      addTearDown(controller.dispose);
      controller.toggle(Brightness.light);
      expect(controller.mode, ThemeMode.dark);
      controller.toggle(Brightness.dark);
      expect(controller.mode, ThemeMode.light);
    });

    test('存的是自定义标记但没有颜色时，忽略这个标记', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ThemeController.useCustomKey: true,
      });
      final ThemeController controller = ThemeController();
      addTearDown(controller.dispose);
      await controller.load();

      expect(controller.useCustom, isFalse);
      expect(controller.seedColor, ThemePreset.sky.seed);
    });

    test('存了坏值也不会让启动失败', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ThemeController.prefsKey: 'not_a_mode',
        ThemeController.presetKey: 'nope',
      });
      final ThemeController controller = ThemeController();
      addTearDown(controller.dispose);
      await controller.load();

      expect(controller.mode, ThemeMode.system);
      expect(controller.preset, ThemePreset.sky);
    });
  });

  group('同一个主色要能生成深浅两套', () {
    test('浅色与深色 scheme 来自同一个种子，但结果不同', () {
      const Color seed = Color(0xFFC89A6B);
      final ThemeData light = AppTheme.build(Brightness.light, seed);
      final ThemeData dark = AppTheme.build(Brightness.dark, seed);

      expect(light.colorScheme.brightness, Brightness.light);
      expect(dark.colorScheme.brightness, Brightness.dark);
      expect(light.colorScheme.primary, isNot(dark.colorScheme.primary));
      // 深色方案的主色要比浅色更亮，才能在深底上看得清
      expect(
        dark.colorScheme.primary.computeLuminance(),
        greaterThan(light.colorScheme.primary.computeLuminance()),
      );
      expect(light.scaffoldBackgroundColor, isNot(dark.scaffoldBackgroundColor));
    });

    test('换成别的主色，配色确实跟着变', () {
      final ThemeData serene = AppTheme.build(Brightness.light, ThemePreset.serene.seed);
      final ThemeData wisteria =
          AppTheme.build(Brightness.light, ThemePreset.wisteria.seed);
      expect(serene.colorScheme.primary, isNot(wisteria.colorScheme.primary));
    });

    test('色板从主色派生：渐变、底色、卡片都跟主色同色调', () {
      final AppPalette mint = AppPalette.fromSeed(ThemePreset.mint.seed, Brightness.light);
      final AppPalette graphite =
          AppPalette.fromSeed(ThemePreset.graphite.seed, Brightness.light);

      expect(mint.heroGradient, isNot(graphite.heroGradient));
      expect(mint.background, isNot(graphite.background));
      // 派生只改「氛围色」，四象限语义色必须保持原样
      expect(mint.quadrantAccent, AppPalette.light.quadrantAccent);
    });

    test('极低饱和度的颜色不会把渐变做成灰色', () {
      final AppPalette palette =
          AppPalette.fromSeed(const Color(0xFF808080), Brightness.light);
      expect(palette.heroGradient.length, 2);
      expect(palette.heroGradient.first, isNot(palette.heroGradient.last));
    });
  });

  group('桌面品牌', () {
    test('文案风格与桌面名称一一对应', () {
      expect(LauncherBrand.forStyle(AppCopyStyle.minimal), LauncherBrand.serene);
      expect(LauncherBrand.forStyle(AppCopyStyle.lazy), LauncherBrand.lazy);
    });

    test('两套品牌的名称、图标、alias 都不冲突', () {
      expect(LauncherBrand.serene.launcherName, '坐看云起时');
      expect(LauncherBrand.lazy.launcherName, '专注不了一点');
      expect(LauncherBrand.serene.iconMipmap, 'ic_serene');
      // Lazy 沿用原来的番茄图标，不重绘也不覆盖
      expect(LauncherBrand.lazy.iconMipmap, 'ic_launcher');
      expect(LauncherBrand.serene.alias, isNot(LauncherBrand.lazy.alias));
    });

    test('原生侧回传的 alias 能还原成品牌，未知值返回 null', () {
      expect(LauncherBrand.fromAlias('.LauncherSerene'), LauncherBrand.serene);
      expect(LauncherBrand.fromAlias('.LauncherLazy'), LauncherBrand.lazy);
      expect(LauncherBrand.fromAlias('.MainActivity'), isNull);
      expect(LauncherBrand.fromAlias(null), isNull);
    });

    test('没有原生通道时（桌面端 / 测试环境）不抛异常', () async {
      final LauncherBrandService service = LauncherBrandService();
      expect(await service.current(), isNull);
      expect(await service.apply(LauncherBrand.serene), isFalse);
    });
  });
}
