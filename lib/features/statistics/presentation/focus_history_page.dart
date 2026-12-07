import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_theme.dart';
import '../../../shared/models/focus_session.dart';
import '../../../shared/utils/date_labels.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/round_back_button.dart';
import 'widgets/focus_session_tile.dart';

/// 专注历史记录。
///
/// 按天分组倒序排列，顶部可以按时间范围筛选。这里是「查得到」的地方：
/// 统计页的图表看趋势，这一页看具体每一次练了什么、练了多久。
class FocusHistoryPage extends StatefulWidget {
  const FocusHistoryPage({super.key, this.planId});

  final String? planId;

  @override
  State<FocusHistoryPage> createState() => _FocusHistoryPageState();
}

enum _Filter { all, week, month }

class _FocusHistoryPageState extends State<FocusHistoryPage> {
  _Filter _filter = _Filter.all;

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;

    final List<FocusSession> sessions = _filtered(state);
    final planId = widget.planId;
    final allPlanSessions = planId == null
        ? const <FocusSession>[]
        : state.stats.sessions.where(
            (session) => session.planLink?.planId == planId,
          );
    final planTotal = allPlanSessions.fold<int>(
      0,
      (seconds, session) => seconds + session.actualFocusSeconds,
    );
    final Map<DateTime, List<FocusSession>> grouped =
        <DateTime, List<FocusSession>>{};
    for (final FocusSession session in sessions) {
      final DateTime day = DateUtils.dateOnly(session.startedAt);
      grouped.putIfAbsent(day, () => <FocusSession>[]).add(session);
    }

    return Scaffold(
      body: AppPage(
        padding: const EdgeInsets.fromLTRB(
          AppDimens.pagePadding,
          8,
          AppDimens.pagePadding,
          40,
        ),
        children: <Widget>[
          Row(
            children: <Widget>[
              const RoundBackButton(),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  copy.statsHistoryTitle,
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                copy.statsTimesValue(sessions.length),
                style: TextStyle(
                  fontSize: 12,
                  color: palette.textTertiary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
          if (planId != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '该计划累计：' + DateLabels.duration((planTotal / 60).round()),
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              _FilterChip(
                label: copy.statsFilterAll,
                selected: _filter == _Filter.all,
                onTap: () => setState(() => _filter = _Filter.all),
              ),
              const SizedBox(width: 8),
              _FilterChip(
                label: copy.statsFilterWeek,
                selected: _filter == _Filter.week,
                onTap: () => setState(() => _filter = _Filter.week),
              ),
              const SizedBox(width: 8),
              _FilterChip(
                label: copy.statsFilterMonth,
                selected: _filter == _Filter.month,
                onTap: () => setState(() => _filter = _Filter.month),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (sessions.isEmpty)
            AppCard(
              showShadow: false,
              padding: const EdgeInsets.symmetric(vertical: 30),
              child: Center(
                child: Text(
                  copy.statsHistoryEmpty,
                  style: TextStyle(fontSize: 12.5, color: palette.textTertiary),
                ),
              ),
            )
          else
            for (final MapEntry<DateTime, List<FocusSession>> entry
                in grouped.entries) ...<Widget>[
              _DayHeader(
                day: entry.key,
                today: state.today,
                count: entry.value.length,
                copy: copy,
              ),
              const SizedBox(height: 4),
              AppCard(
                showShadow: false,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Column(
                  children: <Widget>[
                    for (int i = 0; i < entry.value.length; i++) ...<Widget>[
                      if (i > 0) Divider(height: 1, color: palette.border),
                      FocusSessionTile(
                        session: entry.value[i],
                        today: state.today,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
        ],
      ),
    );
  }

  List<FocusSession> _filtered(AppState state) {
    final DateTime today = state.today;
    final matching = widget.planId == null
        ? state.stats.sessions
        : state.stats.sessions
              .where((s) => s.planLink?.planId == widget.planId)
              .toList(growable: false);
    final DateTime from;
    switch (_filter) {
      case _Filter.all:
        return matching;
      case _Filter.week:
        from = today.subtract(const Duration(days: 6));
      case _Filter.month:
        from = today.subtract(const Duration(days: 29));
    }
    return matching
        .where(
          (FocusSession s) => !DateUtils.dateOnly(s.startedAt).isBefore(from),
        )
        .toList(growable: false);
  }
}

/// 一天的分组标题：日期 + 当天次数
class _DayHeader extends StatelessWidget {
  const _DayHeader({
    required this.day,
    required this.today,
    required this.count,
    required this.copy,
  });

  final DateTime day;
  final DateTime today;
  final int count;
  final AppCopy copy;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 2),
      child: Row(
        children: <Widget>[
          Text(
            DateLabels.relativeDay(day, today),
            style: TextStyle(
              fontSize: 12,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            DateLabels.weekday(day),
            style: TextStyle(
              fontSize: 10.5,
              height: 1.3,
              color: palette.textTertiary,
            ),
          ),
          const Spacer(),
          Text(
            copy.statsTimesValue(count),
            style: TextStyle(
              fontSize: 10.5,
              height: 1.3,
              color: palette.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary.withValues(alpha: 0.12)
              : palette.cardSubtle,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            height: 1.3,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? scheme.primary : palette.textSecondary,
          ),
        ),
      ),
    );
  }
}
