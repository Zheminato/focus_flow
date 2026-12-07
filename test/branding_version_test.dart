import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:focus_flow/app/branding/app_branding.dart';

/// V1.1.1 修过的一次事故：`pubspec.yaml` 升了版本，
/// `AppBranding` 里的三个常量忘了同步，结果设置页仍显示旧版本号。
///
/// 版本号有两份来源（pubspec 给 Android 包用，AppBranding 给界面用），
/// 只能靠测试把它们钉在一起，否则下次还会漏。
void main() {
  group('品牌版本号与 pubspec 一致', () {
    test('version / buildNumber / fullVersion 都跟 pubspec.yaml 对得上', () {
      final RegExpMatch? match = RegExp(
        r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$',
        multiLine: true,
      ).firstMatch(File('pubspec.yaml').readAsStringSync());

      expect(match, isNotNull, reason: 'pubspec.yaml 里没找到 version: x.y.z+n');

      final String version = match!.group(1)!;
      final String buildNumber = match.group(2)!;

      expect(AppBranding.version, version);
      expect(AppBranding.buildNumber, buildNumber);
      expect(AppBranding.fullVersion, '$version+$buildNumber');
    });
  });
}
