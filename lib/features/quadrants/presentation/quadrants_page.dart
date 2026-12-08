import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/theme/app_motion.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_theme.dart';
import '../../../shared/models/plan_entry.dart';
import '../../../shared/models/quadrant.dart';
import '../../../shared/models/quadrant_range.dart';
import '../../../shared/utils/task_actions.dart';
import '../../../shared/widgets/motion.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/progress.dart';
import '../../sync/presentation/widgets/sync_quick_button.dart';
import 'widgets/quadrant_card.dart';

/// 四象限页：艾森豪威尔法则的四宫格。
///
/// 四宫格里放的是「计划」：计划才有象限这个属性，计时项只是拿去反复用的
/// 专注模板，不参与分类。
///
/// V1.1.2 起有四象限自己的时间范围（今天 / 本周 / 本月）。范围是页面状态，
/// 不进数据库：它描述的是「我现在想看哪一段」，不是数据本身的属性，
/// 重启后回到「今天」才是用户期待的默认。
class QuadrantsPage extends StatefulWidget {
  const QuadrantsPage({super.key});

  @override
  State<QuadrantsPage> createState() => _QuadrantsPageState();
}

class _QuadrantsPageState extends State<QuadrantsPage> {
  /// 默认只看今天。
  ///
  /// 「四象限」问的是「现在先做哪件」，默认给一个月会让人一进来就面对
  /// 几十条待办，反而看不出轻重缓急。
  QuadrantRange _range = QuadrantRange.day;

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);

    // 展示的是「当前范围内该处理的事」：普通计划与重复计划统一按范围过滤，
    // 已完成沉到格子末尾。计数必须跟展示走同一份数据，
    // 否则会出现「标着 40 项，格子里只有 5 条」。
    final Map<Quadrant, List<PlanEntry>> grouped =
        <Quadrant, List<PlanEntry>>{
          for (final Quadrant quadrant in Quadrant.values)
            quadrant: state.plansInQuadrant(quadrant, range: _range),
        };
    final int total = grouped.values.fold<int>(
      0,
      (int sum, List<PlanEntry> plans) => sum + plans.length,
    );
    final int done = grouped.values
        .expand((List<PlanEntry> plans) => plans)
        .where((PlanEntry plan) => plan.isDone)
        .length;

    // 四个格子按象限顺序依次浮上来：一眼能看出这是「一组」而不是四张
    // 各自独立的卡片。位移只有 8vp，落位后与 V1.1.0 的排布完全一致。
    Widget card(Quadrant quadrant) {
      return MotionEnter(
        delay: AppMotion.stagger(context, quadrant.index),
        child: QuadrantCard(
          quadrant: quadrant,
          plans: grouped[quadrant] ?? const <PlanEntry>[],
          today: state.today,
          onToggle: (String id) => togglePlanWithFeedback(context, state, id),
        ),
      );
    }

    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          // 大屏上四个格子会横向拉得很宽，长句子一行几十个字很难读；
          // 这里限制内容最大宽度并居中，把多余空间留白而不是摊给卡片。
          final bool wide = constraints.maxWidth >= 1000;
          final double horizontal = wide ? 36 : 20;
          final double gap = wide ? 16 : 12;

          final Widget grid;
          if (constraints.maxHeight < 520) {
            // 手机横屏（393 高）放不下 2×2：四个格子各拿到 60 左右的
            // 高度，连标题都排不完。这时候改成可滚动的单列，
            // 每个象限给足 220 高，比硬挤成四格能读得多。
            grid = ListView(
              padding: EdgeInsets.zero,
              children: <Widget>[
                for (final Quadrant quadrant in Quadrant.values) ...<Widget>[
                  SizedBox(height: 220, child: card(quadrant)),
                  if (quadrant != Quadrant.values.last) SizedBox(height: gap),
                ],
                // 底部给悬浮导航留位置，最后一项才不会被挡住
                SizedBox(
                  height: AppDimens.navBarReservedSpace +
                      MediaQuery.viewPaddingOf(context).bottom,
                ),
              ],
            );
          } else {
            grid = Column(
              children: <Widget>[
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(child: card(Quadrant.urgentImportant)),
                      SizedBox(width: gap),
                      Expanded(child: card(Quadrant.importantNotUrgent)),
                    ],
                  ),
                ),
                SizedBox(height: gap),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(child: card(Quadrant.urgentNotImportant)),
                      SizedBox(width: gap),
                      Expanded(child: card(Quadrant.notUrgentNotImportant)),
                    ],
                  ),
                ),
              ],
            );
          }

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1440),
              child: Padding(
                padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 0),
                child: Column(
                  children: <Widget>[
                    PageHeader(
                      title: copy.quadrantsTitle,
                      subtitle: copy.quadrantsSubtitle,
                      trailing: const SyncQuickButton(),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        _RangeSwitch(
                          range: _range,
                          onRange: (QuadrantRange value) {
                            if (value == _range) {
                              return;
                            }
                            setState(() => _range = value);
                          },
                        ),
                        const SizedBox(width: 10),
                        // 光有「本周」两个字看不出是哪一周，把区间写出来
                        Expanded(
                          child: Text(
                            copy.quadrantsRangeTitle(_range, state.today),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 10,
                              height: 1.3,
                              color: palette.textTertiary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        TagPill(
                          label: copy.quadrantsAllCount(total),
                          icon: Icons.checklist_rounded,
                          color: palette.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        TagPill(
                          label: copy.quadrantsDoneCount(done),
                          icon: Icons.check_rounded,
                          color: palette.textSecondary,
                        ),
                        const Spacer(),
                        Text(
                          copy.quadrantsLaw,
                          style: TextStyle(
                            fontSize: wide ? 11 : 10,
                            height: 1.3,
                            color: palette.textTertiary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      // 换范围时整块交叉淡入一次：说明「换的是内容，不是布局」。
                      // key 用范围本身，切回原范围不会重播。
                      child: MotionCrossFade(
                        childKey: ValueKey<QuadrantRange>(_range),
                        child: grid,
                      ),
                    ),
                    // 为悬浮导航栏预留空间（单列模式已在滚动内容里留过）
                    if (constraints.maxHeight >= 520)
                      SizedBox(
                        height: AppDimens.navBarReservedSpace +
                            MediaQuery.viewPaddingOf(context).bottom,
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 日 / 周 / 月三段切换。
///
/// 与全屏日历的月 / 周 / 三天切换同一套视觉：胶囊底、选中项实心填主色。
/// 这里不抽成公共组件，是因为两处的语义与格数不同（日历还要「三天」），
/// 硬合并会把参数堆成一个小框架，反而更难读。
class _RangeSwitch extends StatelessWidget {
  const _RangeSwitch({required this.range, required this.onRange});

  final QuadrantRange range;
  final ValueChanged<QuadrantRange> onRange;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);

    String labelOf(QuadrantRange value) => switch (value) {
      QuadrantRange.day => copy.quadrantsRangeDay,
      QuadrantRange.week => copy.quadrantsRangeWeek,
      QuadrantRange.month => copy.quadrantsRangeMonth,
    };

    Widget cell(QuadrantRange value) {
      final bool active = range == value;
      return MotionPress(
        scale: 0.94,
        child: InkWell(
          onTap: () => onRange(value),
          borderRadius: BorderRadius.circular(999),
          child: AnimatedContainer(
            duration: AppMotion.of(context, AppMotion.quick),
            curve: AppMotion.standard,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              color: active
                  ? Theme.of(context).colorScheme.primary
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              labelOf(value),
              style: TextStyle(
                fontSize: 11.5,
                height: 1.2,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active
                    ? Theme.of(context).colorScheme.onPrimary
                    : palette.textSecondary,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: palette.cardSubtle,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final QuadrantRange value in QuadrantRange.values)
            cell(value),
        ],
      ),
    );
  }
}
