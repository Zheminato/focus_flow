import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_theme.dart';
import '../../../shared/models/plan_entry.dart';
import '../../../shared/models/quadrant.dart';
import '../../../shared/utils/task_actions.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/progress.dart';
import '../../../shared/widgets/theme_toggle_button.dart';
import '../../plans/presentation/widgets/planner_interactions.dart';
import 'widgets/quadrant_card.dart';

/// 四象限页：艾森豪威尔法则的四宫格。
///
/// 四宫格里放的是「计划」：计划才有象限这个属性，计时项只是拿去反复用的
/// 专注模板，不参与分类。
class QuadrantsPage extends StatefulWidget {
  const QuadrantsPage({super.key});

  @override
  State<QuadrantsPage> createState() => _QuadrantsPageState();
}

class _QuadrantsPageState extends State<QuadrantsPage> {
  Quadrant? _filter;
  bool _grouped = true;

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final AppCopy copy = CopyScope.of(context);
    final bool desktop = Theme.of(context).platform == TargetPlatform.windows;
    // 四象限按全部日期展示计划，计数也用全部日期；
    // 标签不再写「今日 N 项」，避免出现「今日 3 项」里含明天计划。
    final int total = state.planCount;
    final int done = state.donePlanCount;

    final plansByQuadrant = {
      for (final quadrant in Quadrant.values)
        quadrant: state.plansInQuadrant(quadrant),
    };
    final filter = desktop ? _filter : null;
    final ungrouped = desktop && !_grouped;
    final unclassified = plansByQuadrant[Quadrant.unclassified]!;
    final display = filter == null
        ? (ungrouped
              ? (plansByQuadrant.values.expand((plans) => plans).toList()
                  ..sort((a, b) {
                    final byTime = a.at.compareTo(b.at);
                    return byTime == 0 ? a.id.compareTo(b.id) : byTime;
                  }))
              : null)
        : plansByQuadrant[filter];

    final interactions = PlannerInteractions(context);
    Widget card(
      Quadrant quadrant, {
      List<PlanEntry>? overridePlans,
      bool showGroupHeading = true,
    }) {
      return QuadrantCard(
        quadrant: quadrant,
        plans: overridePlans ?? plansByQuadrant[quadrant]!,
        today: state.today,
        desktop: desktop,
        showGroupHeading: showGroupHeading,
        onToggle: (String id) => togglePlanWithFeedback(context, state, id),
        onEdit: desktop
            ? (plan) => interactions.openEditor(plan.at, plan: plan)
            : null,
        onFocus: desktop ? (plan) => interactions.startPlanFocus(plan) : null,
      );
    }

    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          // 大屏上四个格子会横向拉得很宽，长句子一行几十个字很难读；
          // 这里限制内容最大宽度并居中，把多余空间留白而不是摊给卡片。
          final bool wide = constraints.maxWidth >= 1000;
          final double horizontal = desktop
              ? R2DesktopMetrics.pagePadding
              : (wide ? 36 : 20);
          final double gap = wide ? 16 : 12;
          final bool singleColumn = desktop
              ? constraints.maxWidth < 550 || constraints.maxHeight < 565
              : constraints.maxHeight < 520;
          final double bottomInset = desktop
              ? 20
              : AppDimens.navBarReservedSpace +
                    MediaQuery.viewPaddingOf(context).bottom;

          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: desktop ? 1240 : 1440),
              child: Padding(
                padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 0),
                child: Column(
                  children: <Widget>[
                    PageHeader(
                      title: copy.quadrantsTitle,
                      subtitle: copy.quadrantsSubtitle,
                      trailing: const ThemeToggleButton(),
                    ),
                    const SizedBox(height: 14),
                    if (desktop)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            TagPill(
                              label: filter == null
                                  ? copy.quadrantsAllCount(total)
                                  : '显示 ${display!.length} 项',
                              icon: Icons.checklist_rounded,
                              color: palette.textSecondary,
                            ),
                            TagPill(
                              label: copy.quadrantsDoneCount(
                                filter == null
                                    ? done
                                    : display!
                                          .where((plan) => plan.isDone)
                                          .length,
                              ),
                              icon: Icons.check_rounded,
                              color: palette.textSecondary,
                            ),
                            PopupMenuButton<int>(
                              key: const ValueKey('quadrant-filter'),
                              tooltip: '筛选四象限',
                              initialValue: filter?.index ?? -1,
                              onSelected: (selected) => setState(() {
                                _filter = selected < 0
                                    ? null
                                    : Quadrant.values[selected];
                              }),
                              itemBuilder: (_) => [
                                const PopupMenuItem(
                                  key: ValueKey('quadrant-filter-all'),
                                  value: -1,
                                  child: Text('全部象限'),
                                ),
                                for (final quadrant in Quadrant.values)
                                  PopupMenuItem(
                                    key: ValueKey(
                                      'quadrant-filter-option-${quadrant.index}',
                                    ),
                                    value: quadrant.index,
                                    child: Text(copy.quadrantName(quadrant)),
                                  ),
                              ],
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.filter_list_rounded,
                                      size: 17,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      filter == null
                                          ? '全部象限'
                                          : copy.quadrantName(filter),
                                    ),
                                    const Icon(
                                      Icons.expand_more_rounded,
                                      size: 17,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (filter == null &&
                                _grouped &&
                                unclassified.isNotEmpty)
                              ActionChip(
                                key: const ValueKey(
                                  'quadrant-unclassified-summary',
                                ),
                                label: Text('未分类 ${unclassified.length} 项'),
                                onPressed: () => setState(
                                  () => _filter = Quadrant.unclassified,
                                ),
                              ),
                            FilterChip(
                              key: const ValueKey('quadrant-grouped'),
                              label: const Text('分组显示'),
                              selected: _grouped,
                              onSelected: (selected) =>
                                  setState(() => _grouped = selected),
                            ),
                          ],
                        ),
                      )
                    else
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
                          if (!desktop || constraints.maxWidth >= 430)
                            Text(
                              copy.quadrantsLaw,
                              style: TextStyle(
                                fontSize: desktop ? 12 : (wide ? 11 : 10),
                                height: 1.3,
                                color: desktop
                                    ? palette.textSecondary
                                    : palette.textTertiary,
                              ),
                            ),
                        ],
                      ),
                    const SizedBox(height: 14),
                    Expanded(
                      // 手机横屏（393 高）放不下 2×2：四个格子各拿到 60 左右的
                      // 高度，连标题都排不完。这时候改成可滚动的单列，
                      // 每个象限给足 220 高，比硬挤成四格能读得多。
                      child: desktop && display != null
                          ? card(
                              filter ?? Quadrant.importantNotUrgent,
                              overridePlans: display,
                              showGroupHeading: !ungrouped,
                            )
                          : singleColumn
                          ? ListView(
                              padding: EdgeInsets.zero,
                              children: <Widget>[
                                for (final Quadrant quadrant
                                    in Quadrant.classified) ...<Widget>[
                                  SizedBox(
                                    height: desktop ? 244 : 220,
                                    child: card(quadrant),
                                  ),
                                  if (quadrant != Quadrant.classified.last)
                                    SizedBox(height: gap),
                                ],
                                // 底部给悬浮导航留位置，最后一项才不会被挡住
                                SizedBox(height: bottomInset),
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
                    if (!singleColumn) SizedBox(height: bottomInset),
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
