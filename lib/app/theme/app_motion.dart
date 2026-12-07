import 'package:material_ui/material_ui.dart';

/// FocusFlow 全站动画规范。
///
/// V1.1.1 之前，动画时长与曲线散落在各个组件里（140 / 150 / 160 / 180 /
/// 200 / 220 / 250 / 260 / 280 / 400 / 700 ms 十一种时长，只有三条曲线），
/// 同一类交互在不同页面的手感并不一致。这里把「多久、怎么走、走多远」
/// 收敛成一套常量，所有动效都必须从这里取值，不再写字面量。
///
/// 三条原则：
/// 1. **只为状态变化服务**：动效解释「什么变了」，不做无意义的装饰；
/// 2. **不改变布局**：一律用 transform / opacity 或隐式动画的尺寸插值，
///    控件的位置与占位在动画前后完全一致，不会把内容推来推去；
/// 3. **可关闭**：系统开启「减少动态效果」后，全部时长归零，界面直接到位。
class AppMotion {
  const AppMotion._();

  // ── 时长 ────────────────────────────────────────────────────────────
  //
  // 分档依据：人眼对「即时」的判断阈值约 100ms，超过 400ms 会被感知为等待。
  // 小控件（勾选、胶囊、图标）走 quick；容器与导航走 base；
  // 页面级入场与图表生长走 slow / emphasis。

  /// 按压反馈（按下 / 抬起）
  static const Duration instant = Duration(milliseconds: 90);

  /// 小控件状态变化：勾选、胶囊选中、图标切换、颜色过渡
  static const Duration quick = Duration(milliseconds: 150);

  /// 标准过渡：导航切换、展开收起、淡入淡出、卡片入场
  static const Duration base = Duration(milliseconds: 220);

  /// 页面级 / 大面板入场
  static const Duration slow = Duration(milliseconds: 320);

  /// 强调：进度条、图表生长这类需要被看清的过程
  static const Duration emphasis = Duration(milliseconds: 460);

  // ── 曲线 ────────────────────────────────────────────────────────────

  /// 标准进入 / 展开：快出后减速，最贴合 Material 的「减速」语义
  static const Curve standard = Curves.easeOutCubic;

  /// 进入的柔和版本（透明度变化用它，避免前段过快显得闪）
  static const Curve enter = Curves.easeOut;

  /// 离开：加速淡出，比进入更快收尾
  static const Curve exit = Curves.easeInCubic;

  /// 数值 / 进度生长：末段更平，读数停得住
  static const Curve emphasisCurve = Curves.easeOutQuint;

  /// 弹入：勾选、徽标这类需要一点「弹性」的小元素
  static const Curve spring = Curves.easeOutBack;

  // ── 位移 / 缩放 ─────────────────────────────────────────────────────

  /// 入场时的上移距离（vp）。再大就有「从屏幕外飞进来」的廉价感。
  static const double lift = 8;

  /// 按压缩放比例。
  ///
  /// 1.0 完全没反馈；0.985 只有约 1.5%，在手机上几乎看不出来（V1.1.1 初版
  /// 就是取这个值，真机验证时被判为「感觉不明显」）；0.95 又像在抖。
  /// 0.96（约 4%）是能明确感知、又不会让卡片明显跳动的一档。
  static const double pressScale = 0.96;

  /// 列表错峰入场的单条间隔
  static const double staggerStep = 0.045;

  /// 单次入场最多错峰多少条：再往后统一用最后一档的延迟，
  /// 否则长列表末尾要等一秒多才出现。
  static const int staggerLimit = 8;

  // ── 辅助功能 ────────────────────────────────────────────────────────

  /// 系统是否要求「减少动态效果」（Android 的「移除动画」、
  /// iOS 的「减弱动态效果」都会映射到这里）。
  static bool reduce(BuildContext context) =>
      MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  /// 按辅助功能设置修正时长：减少动态效果时返回 [Duration.zero]，
  /// 隐式动画会直接跳到终值，布局与内容不受影响。
  static Duration of(BuildContext context, Duration duration) =>
      reduce(context) ? Duration.zero : duration;

  /// 第 [index] 条元素的入场延迟（错峰）。
  static Duration stagger(BuildContext context, int index) {
    if (reduce(context)) {
      return Duration.zero;
    }
    final int clamped = index.clamp(0, staggerLimit);
    return Duration(
      milliseconds: (clamped * staggerStep * 1000).round(),
    );
  }

  /// 给 [AnimatedContainer] 之类的隐式动画取一个统一时长。
  static Duration quickOf(BuildContext context) => of(context, quick);

  static Duration baseOf(BuildContext context) => of(context, base);

  static Duration slowOf(BuildContext context) => of(context, slow);

  // ── 按压 ────────────────────────────────────────────────────────────

  /// 按下：几乎跟手，90ms 到位，迟了会觉得「按了没反应」。
  static Duration pressIn(BuildContext context) => of(context, instant);

  /// 抬起：比按下稍慢一点（150ms），让回弹被看见，
  /// 否则手一松就弹回，等于只闪了一下。
  static Duration pressOut(BuildContext context) => of(context, quick);
}
