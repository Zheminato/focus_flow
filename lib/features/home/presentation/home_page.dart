import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/navigation/app_destination.dart';
import '../../../app/navigation/main_shell.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../shared/models/plan_entry.dart';
import '../../../shared/utils/task_actions.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/progress.dart';
import 'widgets/greeting_header.dart';
import 'widgets/today_completion_card.dart';
import 'widgets/today_overview_card.dart';
import 'widgets/today_plan_list.dart';

/// 首页：问候 + 今日概览 + 今日计划 + 完成情况。
///
/// 这里只放「计划」与统计概览，计时器不在首页：
/// 计时入口与运行条都在「计时」页，点底部的迷你条进入全屏专注。
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final List<PlanEntry> plans = state.todayPlans;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= 900;
        final Widget overview = TodayOverviewCard(state: state);
        // 今日计划：标题 + 列表，宽屏下这一列只放它。
        final Widget planList = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SectionHeader(
              title: copy.homeTaskSectionTitle,
              badge: TagPill(label: '${state.doneTodayPlanCount}/${plans.length}'),
              trailingText: copy.homeViewAll,
              onTrailingTap: () => MainShellScope.goTo(context, AppDestination.plans),
            ),
            const SizedBox(height: 8),
            TodayPlanList(
              plans: plans,
              today: state.today,
              onToggle: (String id) => togglePlanWithFeedback(context, state, id),
              minHeight: wide ? 280 : null,
            ),
          ],
        );
        final Widget completion = TodayCompletionCard(state: state);
        return AppPage(
          children: <Widget>[
            GreetingHeader(compact: wide),
            SizedBox(height: wide ? 18 : 22),
            if (wide)
              // 宽屏两列：左边都是「今天怎么样」的量化信息，
              // 右边是「今天要做什么」。原来左列只有一张概览卡，
              // 右列两张，两边高低差一截，下半屏整片空着。
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    flex: 5,
                    child: Column(
                      children: <Widget>[
                        overview,
                        const SizedBox(height: 22),
                        completion,
                      ],
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(flex: 6, child: planList),
                ],
              )
            else ...<Widget>[
              overview,
              const SizedBox(height: 26),
              planList,
              const SizedBox(height: 22),
              completion,
            ],
          ],
        );
      },
    );
  }
}
