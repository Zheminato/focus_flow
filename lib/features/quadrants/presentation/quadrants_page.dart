import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_theme.dart';
import '../../../shared/models/quadrant.dart';
import '../../../shared/utils/task_actions.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/progress.dart';
import '../../sync/presentation/widgets/sync_quick_button.dart';
import 'widgets/quadrant_card.dart';

/// 四象限页：艾森豪威尔法则的四宫格。
///
/// 四宫格里放的是「计划」：计划才有象限这个属性，计时项只是拿去反复用的
/// 专注模板，不参与分类。
class QuadrantsPage extends StatelessWidget {
  const QuadrantsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);
    // 四象限按全部日期展示计划，计数也用全部日期；
    // 标签不再写「今日 N 项」，避免出现「今日 3 项」里含明天计划。
    final int total = state.planCount;
    final int done = state.donePlanCount;

    Widget card(Quadrant quadrant) {
      return QuadrantCard(
        quadrant: quadrant,
        plans: state.plansInQuadrant(quadrant),
        today: state.today,
        onToggle: (String id) => togglePlanWithFeedback(context, state, id),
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
                    const SizedBox(height: 14),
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
                    const SizedBox(height: 14),
                    Expanded(
                      // 手机横屏（393 高）放不下 2×2：四个格子各拿到 60 左右的
                      // 高度，连标题都排不完。这时候改成可滚动的单列，
                      // 每个象限给足 220 高，比硬挤成四格能读得多。
                      child: constraints.maxHeight < 520
                          ? ListView(
                              padding: EdgeInsets.zero,
                              children: <Widget>[
                                for (final Quadrant quadrant
                                    in Quadrant.values) ...<Widget>[
                                  SizedBox(
                                    height: 220,
                                    child: card(quadrant),
                                  ),
                                  if (quadrant != Quadrant.values.last)
                                    SizedBox(height: gap),
                                ],
                                // 底部给悬浮导航留位置，最后一项才不会被挡住
                                SizedBox(
                                  height: AppDimens.navBarReservedSpace +
                                      MediaQuery.viewPaddingOf(context).bottom,
                                ),
                              ],
                            )
                          : Column(
                              children: <Widget>[
                                Expanded(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: <Widget>[
                                      Expanded(
                                        child: card(Quadrant.urgentImportant),
                                      ),
                                      SizedBox(width: gap),
                                      Expanded(
                                        child: card(
                                          Quadrant.importantNotUrgent,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(height: gap),
                                Expanded(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: <Widget>[
                                      Expanded(
                                        child: card(
                                          Quadrant.urgentNotImportant,
                                        ),
                                      ),
                                      SizedBox(width: gap),
                                      Expanded(
                                        child: card(
                                          Quadrant.notUrgentNotImportant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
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
