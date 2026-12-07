import 'package:material_ui/material_ui.dart';

import '../../../shared/models/plan_entry.dart';
import '../../../shared/models/quadrant.dart';

/// 四象限的取数规则：哪些计划算「这个象限当前要处理的事」。
///
/// 抽成独立函数而不是写在页面里，原因有两条：
/// - 过滤规则属于业务口径，不只是视觉问题，页面拿到的应该就是该显示的集合；
/// - 口径可以被单元测试直接覆盖，不必为了验证「昨天那期没出现」
///   去驱动一整个四宫格。
///
/// 规则：
/// 1. 只取归类到该象限的计划（`quadrant == null` 的未归类计划永远不会出现）；
/// 2. **普通计划**保持 V1.1.0 的口径：不看日期，全部列出；
/// 3. **重复计划**只看实际安排在「今天」的那一期。过去与未来生成的周期
///    仍然留在库里（日历、提醒、历史都要用），只是不进四象限；
/// 4. 同一系列今天最多出现一条：即使库里因为异常出现了重复行，
///    也只展示第一条，不会让一个系列刷满整格。
///
/// 「今天」的判断一律用本地日期（[DateUtils.dateOnly] + [DateUtils.isSameDay]），
/// 不碰 UTC：东八区凌晨 0~8 点用 UTC 判断会把「今天」算成昨天。
class QuadrantPlans {
  const QuadrantPlans._();

  /// 某个象限当前应该展示的计划，按时间升序。
  static List<PlanEntry> forQuadrant(
    Iterable<PlanEntry> all, {
    required Quadrant quadrant,
    required DateTime today,
  }) {
    final DateTime day = DateUtils.dateOnly(today);
    final Set<String> seenSeries = <String>{};
    final List<PlanEntry> result = <PlanEntry>[];

    for (final PlanEntry plan in all) {
      if (plan.quadrant != quadrant) {
        continue;
      }
      final String? seriesId = plan.seriesId;
      if (seriesId != null) {
        // 重复计划：按「当前实际安排」判断，而不是原始槽位。
        // 某一期被单独挪到明天后，它的 at 就是明天，今天自然不显示；
        // 反过来把明天那期挪到今天，今天就会显示它。
        if (!DateUtils.isSameDay(plan.at, day)) {
          continue;
        }
        if (!seenSeries.add(seriesId)) {
          continue;
        }
      }
      result.add(plan);
    }

    result.sort(_byTime);
    return List<PlanEntry>.unmodifiable(result);
  }

  /// 四个象限加起来的可见条数（四象限页的「共 N 项」用它，
  /// 避免出现「标着 200 项，格子里只有 5 条」）
  static int countVisible(
    Iterable<PlanEntry> all, {
    required DateTime today,
  }) {
    return Quadrant.values.fold<int>(
      0,
      (int sum, Quadrant quadrant) =>
          sum + forQuadrant(all, quadrant: quadrant, today: today).length,
    );
  }

  static int _byTime(PlanEntry a, PlanEntry b) {
    final int byTime = a.at.compareTo(b.at);
    if (byTime != 0) {
      return byTime;
    }
    return a.createdAt.compareTo(b.createdAt);
  }
}
