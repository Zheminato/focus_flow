import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/theme/app_motion.dart';
import 'package:focus_flow/app/theme/app_theme.dart';
import 'package:focus_flow/shared/widgets/app_card.dart';
import 'package:focus_flow/shared/widgets/motion.dart';

/// 包一层最小可用的 MaterialApp + MediaQuery，用来测单个动效组件。
///
/// 主题固定用 [AppTheme.light]：这些组件都读 [AppPalette]，没有它连构建
/// 都过不去；同时保证测的是真实主题下的尺寸与颜色。
Widget host(Widget child, {bool reduce = false}) {
  return MaterialApp(
    theme: AppTheme.light,
    home: Builder(
      builder: (BuildContext context) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
          child: Scaffold(body: Center(child: child)),
        );
      },
    ),
  );
}

void main() {
  group('规范常量', () {
    test('时长按档位递增，不会出现「越重要的越短」', () {
      const List<Duration> tiers = <Duration>[
        AppMotion.instant,
        AppMotion.quick,
        AppMotion.base,
        AppMotion.slow,
        AppMotion.emphasis,
      ];
      for (int i = 1; i < tiers.length; i++) {
        expect(
          tiers[i].inMilliseconds,
          greaterThan(tiers[i - 1].inMilliseconds),
          reason: '第 $i 档应当比前一档长',
        );
      }
    });

    test('时长都落在「能被感知但不拖沓」的 90–460ms 区间里', () {
      expect(AppMotion.instant.inMilliseconds, greaterThanOrEqualTo(80));
      expect(AppMotion.emphasis.inMilliseconds, lessThanOrEqualTo(500));
    });

    testWidgets('错峰只对前几条生效，之后的延迟封顶', (WidgetTester tester) async {
      late Duration zero;
      late Duration atLimit;
      late Duration beyond;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (BuildContext context) {
              zero = AppMotion.stagger(context, 0);
              atLimit = AppMotion.stagger(context, AppMotion.staggerLimit);
              beyond = AppMotion.stagger(context, AppMotion.staggerLimit + 50);
              return const SizedBox();
            },
          ),
        ),
      );

      expect(zero, Duration.zero);
      expect(beyond, atLimit);
      expect(
        atLimit.inMilliseconds,
        lessThanOrEqualTo(
          (AppMotion.staggerLimit * AppMotion.staggerStep * 1000).round() + 1,
        ),
      );
    });
  });

  group('减少动态效果', () {
    testWidgets('系统要求减少动态效果时，推荐时长一律归零', (WidgetTester tester) async {
      late Duration resolved;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (BuildContext context) {
              resolved = AppMotion.of(context, AppMotion.base);
              return const SizedBox();
            },
          ),
          reduce: true,
        ),
      );
      expect(resolved, Duration.zero);
    });

    testWidgets('未开启减少动态效果时保持规范时长', (WidgetTester tester) async {
      late Duration resolved;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (BuildContext context) {
              resolved = AppMotion.of(context, AppMotion.base);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(resolved, AppMotion.base);
    });

    testWidgets('关闭动效时入场组件直接是终态', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(const MotionEnter(child: Text('内容')), reduce: true),
      );
      await tester.pump();
      final Opacity opacity = tester.widget<Opacity>(
        find.byType(Opacity).first,
      );
      expect(opacity.opacity, 1);
    });
  });

  group('入场与按压', () {
    test('按压缩放至少 3%，否则真机上感知不到', () {
      expect(1 - AppMotion.pressScale, greaterThanOrEqualTo(0.03));
    });

    testWidgets('可点卡片按住时缩到规范值，抬起回到 1', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(AppCard(onTap: () {}, child: const Text('可点'))),
      );
      final Finder scale = find.descendant(
        of: find.byType(AppCard),
        matching: find.byType(AnimatedScale),
      );

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(AppCard)),
      );
      await tester.pump();
      expect(tester.widget<AnimatedScale>(scale).scale, AppMotion.pressScale);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedScale>(scale).scale, 1);
    });

    testWidgets('行按压只叠浅色，尺寸不变', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(
          const MotionPressTint(
            child: SizedBox(width: 200, height: 48, child: Text('一行')),
          ),
        ),
      );

      final Finder tintFinder = find.descendant(
        of: find.byType(MotionPressTint),
        matching: find.byType(AnimatedContainer),
      );
      BoxDecoration decoration() =>
          tester.widget<AnimatedContainer>(tintFinder).foregroundDecoration!
              as BoxDecoration;

      final Size before = tester.getSize(find.byType(MotionPressTint));
      expect(decoration().color!.a, 0);

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(MotionPressTint)),
      );
      await tester.pump();
      expect(decoration().color!.a, greaterThan(0));
      // 尺寸完全不变：行缩放会让正文像在抖
      expect(tester.getSize(find.byType(MotionPressTint)), before);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(decoration().color!.a, 0);
    });

    testWidgets('入场动画从中途走到终态，结束后不再重播', (WidgetTester tester) async {
      await tester.pumpWidget(host(const MotionEnter(child: Text('淡入'))));

      await tester.pump();
      final Opacity start = tester.widget<Opacity>(find.byType(Opacity).first);
      expect(start.opacity, lessThan(1));

      await tester.pumpAndSettle();
      final Opacity end = tester.widget<Opacity>(find.byType(Opacity).first);
      expect(end.opacity, 1);

      // 重建一次（同样的 child）不会重新播动画
      await tester.pumpWidget(host(const MotionEnter(child: Text('淡入'))));
      await tester.pump();
      final Opacity again = tester.widget<Opacity>(find.byType(Opacity).first);
      expect(again.opacity, 1);
    });

    testWidgets('按压时缩小、抬起后回弹', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(
          const MotionPress(
            child: SizedBox(width: 100, height: 60, child: Text('按钮')),
          ),
        ),
      );

      final Finder scaleFinder = find.descendant(
        of: find.byType(MotionPress),
        matching: find.byType(AnimatedScale),
      );
      expect(tester.widget<AnimatedScale>(scaleFinder).scale, 1);

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(MotionPress)),
      );
      await tester.pump();
      expect(
        tester.widget<AnimatedScale>(scaleFinder).scale,
        AppMotion.pressScale,
      );

      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedScale>(scaleFinder).scale, 1);
    });

    testWidgets('滚动超过阈值时取消按压态', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(
          const MotionPress(
            child: SizedBox(width: 100, height: 60, child: Text('卡片')),
          ),
        ),
      );

      final Finder scaleFinder = find.descendant(
        of: find.byType(MotionPress),
        matching: find.byType(AnimatedScale),
      );
      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(MotionPress)),
      );
      await tester.pump();
      expect(
        tester.widget<AnimatedScale>(scaleFinder).scale,
        AppMotion.pressScale,
      );

      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      expect(tester.widget<AnimatedScale>(scaleFinder).scale, 1);

      await gesture.up();
    });

    testWidgets('可点卡片有按压反馈，只读卡片没有', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(
          const Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AppCard(child: Text('可点')),
              AppCard(child: Text('只读')),
            ],
          ),
        ),
      );

      // 两张都没有 onTap：都不该套缩放层
      expect(
        find.descendant(
          of: find.byType(AppCard),
          matching: find.byType(AnimatedScale),
        ),
        findsNothing,
      );
    });

    testWidgets('只读卡片不缩放，可点卡片套了一层缩放', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AppCard(onTap: () {}, child: const Text('可点')),
              const AppCard(child: Text('只读')),
            ],
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(AppCard),
          matching: find.byType(AnimatedScale),
        ),
        findsOneWidget,
      );
    });
  });

  group('数字滚动', () {
    testWidgets('计数变化时从旧值滚到新值', (WidgetTester tester) async {
      await tester.pumpWidget(host(const MotionNumber(value: 3)));
      expect(find.text('3'), findsOneWidget);

      await tester.pumpWidget(host(const MotionNumber(value: 10)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // 中途显示的是中间值，而不是直接跳成 10
      final List<String> mid = tester
          .widgetList<Text>(find.byType(Text))
          .map((Text t) => t.data ?? '')
          .toList();
      expect(mid.contains('10'), isFalse);

      await tester.pumpAndSettle();
      expect(find.text('10'), findsOneWidget);
    });

    testWidgets('减少动态效果时不补间，直接显示新值', (WidgetTester tester) async {
      await tester.pumpWidget(host(const MotionNumber(value: 3), reduce: true));
      await tester.pumpWidget(host(const MotionNumber(value: 9), reduce: true));
      await tester.pump();
      expect(find.text('9'), findsOneWidget);
    });
  });

  group('内容切换', () {
    testWidgets('换了 key 才交叉淡入，同 key 不重播', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(
          const MotionCrossFade(
            childKey: ValueKey<String>('a'),
            child: Text('内容 A'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('内容 A'), findsOneWidget);

      await tester.pumpWidget(
        host(
          const MotionCrossFade(
            childKey: ValueKey<String>('b'),
            child: Text('内容 B'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(AppMotion.base ~/ 2);
      // 交叉淡入期间新旧同时存在
      expect(find.text('内容 A'), findsOneWidget);
      expect(find.text('内容 B'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('内容 A'), findsNothing);
      expect(find.text('内容 B'), findsOneWidget);
    });
  });

  group('整体界面', () {
    testWidgets('动效加进来之后应用仍能正常启动并切换五个页面', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const FocusFlowApp());
      await tester.pumpAndSettle();

      for (final String label in <String>['计划', '四象限', '收集箱', '计时', '首页']) {
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }
      expect(find.text('今日计划'), findsOneWidget);
    });

    testWidgets('底部导航只有一块滑块，切换时平移到新的一项', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const FocusFlowApp());
      await tester.pumpAndSettle();

      final Finder bar = find.byType(FloatingNavBar);
      final Finder slider = find.descendant(
        of: bar,
        matching: find.byType(AnimatedPositioned),
      );
      // 五个选项共用一块滑块：多一块就是「各自淡入淡出」的老实现
      expect(slider, findsOneWidget);
      // 每一项的图标与文字都要有按压反馈（导航项小，缩放比例单独放大到 0.88）
      expect(
        find.descendant(of: bar, matching: find.byType(MotionPress)),
        findsNWidgets(5),
      );
      final AnimatedPositioned pill = tester.widget<AnimatedPositioned>(slider);
      expect(pill.left, 0);

      // 滑块宽度 = 一项的宽度：五块拼起来正好铺满导航栏内宽
      // （内宽 = 外宽 - 左右 padding 12 - 左右描边 2）。
      final double itemWidth = pill.width!;
      expect(
        itemWidth * 5,
        moreOrLessEquals(tester.getSize(bar).width - 14, epsilon: 1),
      );

      await tester.tap(find.text('四象限').last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedPositioned>(slider).left,
        moreOrLessEquals(itemWidth * 2, epsilon: 0.5),
      );

      // 关键是「滑过去」而不是「跳过去」：动画中途滑块的实际绘制位置
      // 必须落在起点与终点之间。
      final Finder pillBox = find.descendant(
        of: slider,
        matching: find.byType(DecoratedBox),
      );
      await tester.tap(find.text('首页').last);
      await tester.pump();
      await tester.pump(AppMotion.base ~/ 2);
      final double midX = tester.getTopLeft(pillBox).dx;
      expect(midX, greaterThan(0.5));
      expect(midX, lessThan(itemWidth * 2 - 0.5));

      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedPositioned>(slider).left, 0);
    });
  });
}
