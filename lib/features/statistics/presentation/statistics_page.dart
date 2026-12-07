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
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/round_back_button.dart';
import '../domain/focus_stats.dart';
import 'focus_history_page.dart';
import 'widgets/focus_bar_chart.dart';
import 'widgets/focus_period_chart.dart';
import 'widgets/focus_pie_chart.dart';
import 'widgets/focus_session_tile.dart';

/// 专注统计页。
///
/// 入口在「计时」页右上角（V0.5.0 起不再挂在首页），数据全部来自
/// SQLite 里的真实专注记录，没有任何演示数据或占位卡片。
class StatisticsPage extends StatefulWidget {
  const StatisticsPage({super.key});

  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

/// 分布卡片的三档时间范围
enum _Range { day, week, month }

class _StatisticsPageState extends State<StatisticsPage> {
  _Range _range = _Range.day;

  /// 月度卡片当前查看的月份（1 号）
  DateTime? _month;

  /// 年度卡片当前查看的年份
  int? _year;

  /// 今日饼图当前选中的分块
  int _sliceIndex = 0;
  FocusSliceDimension _sliceDimension = FocusSliceDimension.timerTask;

  @override
  Widget build(BuildContext context) {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final FocusStats stats = state.stats;
    final DateTime today = state.today;
    final DateTime month = _month ?? DateTime(today.year, today.month);
    final int year = _year ?? today.year;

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
              const Spacer(),
              TextButton.icon(
                onPressed: () => _openHistory(context),
                icon: const Icon(Icons.receipt_long_rounded, size: 16),
                label: Text(copy.statsHistoryTitle),
              ),
            ],
          ),
          const SizedBox(height: 12),
          PageHeader(title: copy.statsTitle, subtitle: copy.statsSubtitle),
          if (stats.hasLegacyIntervalEstimates)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '含旧版专注记录：总时长保留，跨日与时段分布为估算。',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: palette.textSecondary),
              ),
            ),
          const SizedBox(height: 20),
          if (stats.isEmpty)
            _EmptyStats(copy: copy, palette: palette)
          else
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                // 宽屏把「今天 / 分布」和「月 / 年」分成两列：
                // 图表窄一点反而更好读，一列铺满会显得信息很稀。
                final bool wide = constraints.maxWidth >= 900;

                final List<Widget> overview = <Widget>[
                  _CumulativeCard(stats: stats, copy: copy),
                  _TodayCard(stats: stats, copy: copy, today: today),
                  if (stats.todaySeconds > 0)
                    _TodayPieCard(
                      stats: stats,
                      copy: copy,
                      selected: _sliceIndex,
                      dimension: _sliceDimension,
                      onDimensionChanged: (value) => setState(() {
                        _sliceDimension = value;
                        _sliceIndex = 0;
                      }),
                      onSelect: (int index) =>
                          setState(() => _sliceIndex = index),
                    ),
                  _DistributionCard(
                    stats: stats,
                    copy: copy,
                    today: today,
                    range: _range,
                    onRangeChanged: (_Range value) =>
                        setState(() => _range = value),
                    onDayTap: (DateTime day) => _openDay(context, day),
                  ),
                ];

                final List<Widget> calendar = <Widget>[
                  _MonthCard(
                    stats: stats,
                    copy: copy,
                    month: month,
                    today: today,
                    onShift: (int delta) => setState(
                      () => _month = DateTime(month.year, month.month + delta),
                    ),
                    onDayTap: (DateTime day) => _openDay(context, day),
                  ),
                  if (stats.monthSeconds(month) > 0)
                    _PeriodCard(stats: stats, copy: copy, month: month),
                  _YearCard(
                    stats: stats,
                    copy: copy,
                    year: year,
                    onShift: (int delta) =>
                        setState(() => _year = year + delta),
                    onMonthTap: (DateTime value) => setState(() {
                      _month = value;
                    }),
                  ),
                  AppCard(
                    showShadow: false,
                    onTap: () => _openHistory(context),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.history_rounded,
                          size: 18,
                          color: palette.textSecondary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            copy.statsHistoryEntry,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: palette.textPrimary,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: palette.textTertiary,
                        ),
                      ],
                    ),
                  ),
                ];

                if (!wide) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: _stacked(<Widget>[...overview, ...calendar]),
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: _stacked(overview),
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: _stacked(calendar),
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  /// 卡片之间统一留 14 的间距。
  List<Widget> _stacked(List<Widget> cards) {
    final List<Widget> stacked = <Widget>[];
    for (int i = 0; i < cards.length; i++) {
      if (i > 0) {
        stacked.add(const SizedBox(height: 14));
      }
      stacked.add(cards[i]);
    }
    return stacked;
  }

  void _openHistory(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const FocusHistoryPage(),
      ),
    );
  }

  /// 某一天的记录弹层
  void _openDay(BuildContext context, DateTime day) {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final List<FocusSession> sessions = state.stats.sessionsOn(day);

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        final AppPalette palette = AppPalette.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  copy.statsDayLabel(day.month, day.day),
                  style: Theme.of(sheetContext).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                if (sessions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      copy.statsNoRecordOnDay,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.textTertiary,
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: sessions.length,
                      separatorBuilder: (BuildContext context, int index) =>
                          Divider(height: 1, color: palette.border),
                      itemBuilder: (BuildContext context, int index) =>
                          FocusSessionTile(
                            session: sessions[index],
                            today: state.today,
                          ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// 卡片
// -----------------------------------------------------------------------------

/// 累计统计：次数 / 总时长 / 日均
class _CumulativeCard extends StatelessWidget {
  const _CumulativeCard({required this.stats, required this.copy});

  final FocusStats stats;
  final AppCopy copy;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      showShadow: false,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _SectionTitle(title: copy.statsCumulativeTitle),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: _Metric(
                  label: copy.statsTotalCountLabel,
                  value: copy.statsTimesValue(stats.totalCount),
                ),
              ),
              Expanded(
                child: _Metric(
                  label: copy.statsTotalDurationLabel,
                  value: DateLabels.duration(_minutes(stats.totalSeconds)),
                ),
              ),
              Expanded(
                child: _Metric(
                  label: copy.statsAverageLabel,
                  value: DateLabels.duration(
                    _minutes(stats.averageDailySeconds),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static int _minutes(int seconds) => (seconds / 60).round();
}

/// 今日统计
class _TodayCard extends StatelessWidget {
  const _TodayCard({
    required this.stats,
    required this.copy,
    required this.today,
  });

  final FocusStats stats;
  final AppCopy copy;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return AppCard(
      showShadow: false,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _SectionTitle(title: copy.statsTodayTitle),
              const Spacer(),
              Text(
                DateLabels.monthDayWithWeekday(today),
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.3,
                  color: palette.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: _Metric(
                  label: copy.statsTodayCountLabel,
                  value: copy.statsTimesValue(stats.todayCount),
                ),
              ),
              Container(width: 1, height: 32, color: palette.border),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: _Metric(
                    label: copy.statsTodayDurationLabel,
                    value: DateLabels.duration(
                      (stats.todaySeconds / 60).round(),
                    ),
                    valueColor: scheme.primary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 今日专注分布：饼图 + 图例
class _TodayPieCard extends StatelessWidget {
  const _TodayPieCard({
    required this.stats,
    required this.copy,
    required this.selected,
    required this.dimension,
    required this.onDimensionChanged,
    required this.onSelect,
  });

  final FocusStats stats;
  final AppCopy copy;
  final int selected;
  final FocusSliceDimension dimension;
  final ValueChanged<FocusSliceDimension> onDimensionChanged;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final List<FocusSlice> slices = stats.slicesOn(
      stats.today,
      otherLabel: copy.statsOther,
      dimension: dimension,
    );
    if (slices.isEmpty) {
      return const SizedBox.shrink();
    }

    return AppCard(
      showShadow: false,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _SectionTitle(title: copy.statsTodayPieTitle),
              const Spacer(),
              Text(
                copy.statsPieTotal(
                  DateLabels.duration((stats.todaySeconds / 60).round()),
                ),
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.3,
                  color: palette.textTertiary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('按计时项'),
                selected: dimension == FocusSliceDimension.timerTask,
                onSelected: (_) =>
                    onDimensionChanged(FocusSliceDimension.timerTask),
              ),
              ChoiceChip(
                label: const Text('按计划'),
                selected: dimension == FocusSliceDimension.plan,
                onSelected: (_) => onDimensionChanged(FocusSliceDimension.plan),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FocusPieChart(
            slices: slices,
            selected: selected,
            onSelect: onSelect,
            copy: copy,
          ),
          const SizedBox(height: 8),
          Text(
            dimension == FocusSliceDimension.timerTask
                ? copy.statsTodayPieHint
                : '按计划实例归类；自由专注等没有计划关联的时间单独列出。',
            style: TextStyle(
              fontSize: 10.5,
              height: 1.4,
              color: palette.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

/// 本月专注时段分布
class _PeriodCard extends StatelessWidget {
  const _PeriodCard({
    required this.stats,
    required this.copy,
    required this.month,
  });

  final FocusStats stats;
  final AppCopy copy;
  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final List<PeriodFocus> periods = stats.monthPeriods(month);
    final int total = periods.fold<int>(
      0,
      (int sum, PeriodFocus item) => sum + item.seconds,
    );
    if (total <= 0) {
      return const SizedBox.shrink();
    }

    return AppCard(
      showShadow: false,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _SectionTitle(title: copy.statsPeriodTitle),
              const Spacer(),
              Text(
                copy.statsPeriodTotal(
                  DateLabels.duration((total / 60).round()),
                ),
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.3,
                  color: palette.textTertiary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FocusPeriodChart(periods: periods, copy: copy),
          const SizedBox(height: 12),
          Text(
            copy.statsPeriodHint,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.4,
              color: palette.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

/// 专注分布（日 / 周 / 月）
class _DistributionCard extends StatelessWidget {
  const _DistributionCard({
    required this.stats,
    required this.copy,
    required this.today,
    required this.range,
    required this.onRangeChanged,
    required this.onDayTap,
  });

  final FocusStats stats;
  final AppCopy copy;
  final DateTime today;
  final _Range range;
  final ValueChanged<_Range> onRangeChanged;
  final ValueChanged<DateTime> onDayTap;

  @override
  Widget build(BuildContext context) {
    final _Bars bars = _buildBars();
    final AppPalette palette = AppPalette.of(context);

    return AppCard(
      showShadow: false,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _SectionTitle(title: copy.statsTrendTitle),
              const Spacer(),
              _RangeSwitch(range: range, onChanged: onRangeChanged, copy: copy),
            ],
          ),
          const SizedBox(height: 16),
          FocusBarChart(bars: bars.bars, height: 120, maxLabelCount: 8),
          const SizedBox(height: 10),
          Text(
            bars.summary,
            style: TextStyle(
              fontSize: 11,
              height: 1.4,
              color: palette.textTertiary,
            ),
          ),
        ],
      ),
    );
  }

  _Bars _buildBars() {
    switch (range) {
      case _Range.day:
        final List<DailyFocus> days = stats.recentDays(14);
        final int total = days.fold<int>(
          0,
          (int sum, DailyFocus item) => sum + item.seconds,
        );
        return _Bars(
          bars: days
              .map(
                (DailyFocus item) => FocusBar(
                  seconds: item.seconds,
                  label: '${item.day.day}',
                  highlight: DateUtils.isSameDay(item.day, today),
                  onTap: () => onDayTap(item.day),
                ),
              )
              .toList(growable: false),
          summary: _summary(total),
        );
      case _Range.week:
        final DateTime thisWeek = DateLabels.weekStart(today);
        final List<FocusBar> bars = <FocusBar>[];
        int total = 0;
        for (int i = 7; i >= 0; i--) {
          final DateTime start = thisWeek.subtract(Duration(days: 7 * i));
          final int seconds = stats.secondsBetween(
            start,
            start.add(const Duration(days: 6)),
          );
          total += seconds;
          bars.add(
            FocusBar(
              seconds: seconds,
              label: '${start.month}/${start.day}',
              highlight: i == 0,
            ),
          );
        }
        return _Bars(bars: bars, summary: _summary(total));
      case _Range.month:
        final List<FocusBar> bars = <FocusBar>[];
        int total = 0;
        for (int i = 11; i >= 0; i--) {
          final DateTime month = DateTime(today.year, today.month - i);
          final int seconds = stats.monthSeconds(month);
          total += seconds;
          bars.add(
            FocusBar(
              seconds: seconds,
              label: '${month.month}',
              highlight: i == 0,
            ),
          );
        }
        return _Bars(bars: bars, summary: _summary(total));
    }
  }

  String _summary(int seconds) =>
      '${copy.statsTotalDurationLabel} · ${DateLabels.duration((seconds / 60).round())}';
}

class _Bars {
  const _Bars({required this.bars, required this.summary});

  final List<FocusBar> bars;
  final String summary;
}

/// 日 / 周 / 月 分段控件
class _RangeSwitch extends StatelessWidget {
  const _RangeSwitch({
    required this.range,
    required this.onChanged,
    required this.copy,
  });

  final _Range range;
  final ValueChanged<_Range> onChanged;
  final AppCopy copy;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    final List<(String, _Range)> options = <(String, _Range)>[
      (copy.statsRangeDay, _Range.day),
      (copy.statsRangeWeek, _Range.week),
      (copy.statsRangeMonth, _Range.month),
    ];

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: palette.cardSubtle,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final (String label, _Range value) in options)
            GestureDetector(
              onTap: () => onChanged(value),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: range == value ? scheme.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: range == value
                        ? scheme.onPrimary
                        : palette.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 月度统计：切换月份 + 每日分布
class _MonthCard extends StatelessWidget {
  const _MonthCard({
    required this.stats,
    required this.copy,
    required this.month,
    required this.today,
    required this.onShift,
    required this.onDayTap,
  });

  final FocusStats stats;
  final AppCopy copy;
  final DateTime month;
  final DateTime today;
  final ValueChanged<int> onShift;
  final ValueChanged<DateTime> onDayTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final List<DailyFocus> days = stats.monthDays(month);
    final int total = days.fold<int>(
      0,
      (int sum, DailyFocus item) => sum + item.seconds,
    );
    final int activeDays = days.where((DailyFocus d) => d.seconds > 0).length;
    final int average = activeDays == 0 ? 0 : (total / activeDays).round();
    // 次数按会话条数算：同一天做两次就是两次，不是「一天」
    final int count = stats.monthCount(month);

    return AppCard(
      showShadow: false,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _PeriodHeader(
            title: copy.statsMonthStatTitle,
            label: copy.statsMonthLabel(month.year, month.month),
            onPrev: () => onShift(-1),
            onNext: () => onShift(1),
            prevTooltip: copy.statsPrevMonth,
            nextTooltip: copy.statsNextMonth,
          ),
          const SizedBox(height: 14),
          FocusBarChart(
            bars: days
                .map(
                  (DailyFocus item) => FocusBar(
                    seconds: item.seconds,
                    label: '${item.day.day}',
                    highlight: DateUtils.isSameDay(item.day, today),
                    onTap: () => onDayTap(item.day),
                  ),
                )
                .toList(growable: false),
            height: 104,
            maxLabelCount: 7,
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: _Metric(
                  label: copy.statsTotalDurationLabel,
                  value: DateLabels.duration((total / 60).round()),
                ),
              ),
              Expanded(
                child: _Metric(
                  label: copy.statsMonthCountLabel,
                  value: copy.statsTimesValue(count),
                ),
              ),
              Expanded(
                child: _Metric(
                  label: copy.statsAverageLabel,
                  value: DateLabels.duration((average / 60).round()),
                ),
              ),
            ],
          ),
          if (total == 0) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              copy.statsHistoryEmpty,
              style: TextStyle(
                fontSize: 11,
                height: 1.4,
                color: palette.textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 年度统计：切换年份 + 每月分布
class _YearCard extends StatelessWidget {
  const _YearCard({
    required this.stats,
    required this.copy,
    required this.year,
    required this.onShift,
    required this.onMonthTap,
  });

  final FocusStats stats;
  final AppCopy copy;
  final int year;
  final ValueChanged<int> onShift;
  final ValueChanged<DateTime> onMonthTap;

  @override
  Widget build(BuildContext context) {
    final List<MonthlyFocus> months = stats.yearMonths(year);
    final int total = months.fold<int>(
      0,
      (int sum, MonthlyFocus item) => sum + item.seconds,
    );

    return AppCard(
      showShadow: false,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _PeriodHeader(
            title: copy.statsYearTitle,
            label: copy.statsYearLabel(year),
            onPrev: () => onShift(-1),
            onNext: () => onShift(1),
            prevTooltip: copy.statsPrevYear,
            nextTooltip: copy.statsNextYear,
          ),
          const SizedBox(height: 14),
          FocusBarChart(
            bars: months
                .map(
                  (MonthlyFocus item) => FocusBar(
                    seconds: item.seconds,
                    label: '${item.month.month}',
                    highlight:
                        item.month.month == stats.today.month &&
                        year == stats.today.year,
                    onTap: () => onMonthTap(item.month),
                  ),
                )
                .toList(growable: false),
            height: 96,
            maxLabelCount: 12,
          ),
          const SizedBox(height: 12),
          _Metric(
            label: copy.statsTotalDurationLabel,
            value: DateLabels.duration((total / 60).round()),
          ),
        ],
      ),
    );
  }
}

/// 周期卡片头部：标题 + ‹ 周期 ›
class _PeriodHeader extends StatelessWidget {
  const _PeriodHeader({
    required this.title,
    required this.label,
    required this.onPrev,
    required this.onNext,
    required this.prevTooltip,
    required this.nextTooltip,
  });

  final String title;
  final String label;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final String prevTooltip;
  final String nextTooltip;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    return Row(
      children: <Widget>[
        _SectionTitle(title: title),
        const Spacer(),
        _ArrowButton(
          icon: Icons.chevron_left_rounded,
          onTap: onPrev,
          tooltip: prevTooltip,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: palette.textSecondary,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ),
        _ArrowButton(
          icon: Icons.chevron_right_rounded,
          onTap: onNext,
          tooltip: nextTooltip,
        ),
      ],
    );
  }
}

class _ArrowButton extends StatelessWidget {
  const _ArrowButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      icon: Icon(icon, size: 18, color: palette.textTertiary),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
    );
  }
}

/// 卡片小标题
class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return Text(
      title,
      style: TextStyle(
        fontSize: 13,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: palette.textSecondary,
      ),
    );
  }
}

/// 一个指标：小标签 + 数值
class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            height: 1.3,
            color: palette.textTertiary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.fade,
          softWrap: false,
          style: TextStyle(
            fontSize: 16,
            height: 1.2,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: valueColor ?? palette.textPrimary,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// 一条记录都没有时的空状态
class _EmptyStats extends StatelessWidget {
  const _EmptyStats({required this.copy, required this.palette});

  final AppCopy copy;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      showShadow: false,
      padding: const EdgeInsets.fromLTRB(18, 28, 18, 28),
      child: Column(
        children: <Widget>[
          Icon(Icons.insights_rounded, size: 30, color: palette.textTertiary),
          const SizedBox(height: 12),
          Text(
            copy.statsEmptyTitle,
            style: TextStyle(
              fontSize: 14,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            copy.statsEmptyBody,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              height: 1.6,
              color: palette.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}
