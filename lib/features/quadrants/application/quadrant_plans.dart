import 'package:material_ui/material_ui.dart';

import '../../../shared/models/plan_entry.dart';
import '../../../shared/models/quadrant.dart';
import '../../../shared/models/quadrant_range.dart';

/// 四象限的取数规则：哪些计划算「这个象限当前这段范围里要处理的事」。
///
/// 抽成独立函数而不是写在页面里，原因有三条：
/// - 过滤规则属于业务口径，不只是视觉问题，页面拿到的应该就是该显示的集合；
/// - 口径可以被单元测试直接覆盖，不必为了验证「上周做完的事没出现」
///   去驱动一整个四宫格；
/// - 日 / 周 / 月三种范围共用同一套规则，不会各自漂移。
///
/// 规则（V1.1.2 起）：
/// 1. 只取归类到该象限的计划（`quadrant == null` 的未归类计划永远不会出现）；
/// 2. **所有计划都按时间范围过滤**，只看 `at` 是否落在 [QuadrantRange] 里。
///    V1.1.1 对普通计划是「不看日期、全部列出」，于是 12 月 5 日做完的事
///    会一直挂在 12 月 8 日的格子里——这正是 V1.1.2 要修的；
/// 3. **未安排任务**（`scheduled == false`）是例外：它的 `at` 只是创建时刻的
///    占位，不属于任何一天，任何范围都保留它。这类任务恰恰最需要先定优先级，
///    藏起来等于让用户没法给「还没排期的事」分类；
/// 4. **同一重复系列在一个范围内最多出现一条**，取「最早那一期未完成的」，
///    全都完成时取最早的一期。否则「每天」的系列在月视图里会刷出 30 行，
///    把格子铺满——和 V1.1.1 修的是同一类问题；
/// 5. **已完成排在最后**：未完成按时间升序在前，已完成按时间升序在后。
///    做完的事留在原地只会挡住还没做的事。
///
/// 时间范围一律用本地日期（[QuadrantRange] 内部用 [DateUtils.dateOnly]），
/// 不碰 UTC：东八区凌晨 0~8 点用 UTC 判断会把「今天」算成昨天。
class QuadrantPlans {
  const QuadrantPlans._();

  /// 某个象限在指定范围内的计划：未完成在前，已完成在后。
  static List<PlanEntry> forQuadrant(
    Iterable<PlanEntry> all, {
    required Quadrant quadrant,
    required DateTime today,
    QuadrantRange range = QuadrantRange.day,
  }) {
    final List<PlanEntry> picked = <PlanEntry>[];
    // 重复系列先按系列攒起来，等全部扫完再决定留哪一期
    final Map<String, List<PlanEntry>> bySeries = <String, List<PlanEntry>>{};

    for (final PlanEntry plan in all) {
      if (plan.quadrant != quadrant) {
        continue;
      }
      if (!plan.scheduled) {
        // 未安排：`at` 不是真实安排，不参与范围判断
        picked.add(plan);
        continue;
      }
      // 按「当前实际安排」判断，而不是原始槽位：某一期被单独挪到明天后，
      // 它的 at 就是明天，今天自然不显示；反过来把明天那期挪到今天，
      // 今天就会显示它。
      if (!range.contains(plan.at, today)) {
        continue;
      }
      final String? seriesId = plan.seriesId;
      if (seriesId == null) {
        picked.add(plan);
      } else {
        bySeries.putIfAbsent(seriesId, () => <PlanEntry>[]).add(plan);
      }
    }

    for (final List<PlanEntry> occurrences in bySeries.values) {
      occurrences.sort(_byTime);
      PlanEntry chosen = occurrences.first;
      for (final PlanEntry occurrence in occurrences) {
        if (!occurrence.isDone) {
          chosen = occurrence;
          break;
        }
      }
      picked.add(chosen);
    }

    final List<PlanEntry> pending = <PlanEntry>[];
    final List<PlanEntry> finished = <PlanEntry>[];
    for (final PlanEntry plan in picked) {
      (plan.isDone ? finished : pending).add(plan);
    }
    pending.sort(_byTime);
    finished.sort(_byTime);
    return List<PlanEntry>.unmodifiable(<PlanEntry>[...pending, ...finished]);
  }

  /// 四个象限加起来的可见条数（四象限页的「共 N 项」用它，
  /// 避免出现「标着 200 项，格子里只有 5 条」）
  static int countVisible(
    Iterable<PlanEntry> all, {
    required DateTime today,
    QuadrantRange range = QuadrantRange.day,
  }) {
    return Quadrant.values.fold<int>(
      0,
      (int sum, Quadrant quadrant) =>
          sum + forQuadrant(all, quadrant: quadrant, today: today, range: range)
              .length,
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
