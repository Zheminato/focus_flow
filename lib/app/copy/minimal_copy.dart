import '../../features/statistics/domain/focus_stats.dart';
import '../../features/timer/domain/pomodoro_phase.dart';
import '../../shared/models/quadrant.dart';
import '../branding/app_branding.dart';
import '../theme/theme_preset.dart';
import 'app_copy.dart';
import 'webdav_help_copy.dart';
import 'app_copy_style.dart';

/// 风格 A：简约理性。
///
/// 这里的每一句都是 V0.1.0 的原始文案，必须原样保留：
/// 它代表产品最本来的语气——克制、清楚、不打扰。
class MinimalCopy extends AppCopy {
  const MinimalCopy();

  @override
  AppCopyStyle get style => AppCopyStyle.minimal;

  // ---------------------------------------------------------------------------
  // 品牌
  // ---------------------------------------------------------------------------

  @override
  String get appNameCn => AppBranding.nameCn;

  @override
  String get appNameEn => AppBranding.nameEn;

  @override
  String get slogan => AppBranding.slogan;

  @override
  String get brandIntro =>
      'FocusFlow 是一款极简的本地时间管理应用。它帮你记下待办、安排计划、看清时间的去向，'
      '把注意力放回当下这一件事。';

  @override
  String get brandIntroSecondary =>
      '没有账号，没有云端，没有推送。所有数据只保存在这台设备上。';

  // ---------------------------------------------------------------------------
  // 通用
  // ---------------------------------------------------------------------------

  @override
  String get cancel => '取消';

  @override
  String get confirm => '确定';

  @override
  String get undo => '撤销';

  @override
  String get delete => '删除';

  @override
  String get emptyInputHint => '内容不能为空';

  @override
  String get taskDoneToast => '已完成';

  @override
  String get taskUndoneToast => '已取消完成';

  // ---------------------------------------------------------------------------
  // 首页
  // ---------------------------------------------------------------------------

  @override
  String greeting(int hour) {
    if (hour < 5) {
      return '夜深了';
    }
    if (hour < 11) {
      return '早上好';
    }
    if (hour < 13) {
      return '中午好';
    }
    if (hour < 18) {
      return '下午好';
    }
    return '晚上好';
  }

  @override
  String get homeFocusTitle => '今日专注';

  @override
  String focusGoalTag(String duration) => '目标 $duration';

  @override
  String focusRemaining(String duration) => '再专注 $duration 就能达成今日目标';

  @override
  String get focusGoalReached => '今天的目标已经达成，做得很好';

  @override
  String get homeTaskSectionTitle => '今日计划';

  @override
  String get homeViewAll => '查看全部';

  @override
  String get homeTaskEmptyTitle => '今天还没有计划';

  @override
  String get homeTaskEmptyMessage => '去「计划」里添加第一件事，让今天有个开始。';

  @override
  String get homeCompletionTitle => '今日完成情况';

  @override
  String homeCompletionSummary(int done, int left) =>
      left == 0 ? '已完成 $done 项任务' : '已完成 $done 项 · 还剩 $left 项';

  @override
  String homeEncouragement(double progress) {
    return switch (progress) {
      >= 1 => '今天的任务全部完成，好好休息一下。',
      >= 0.6 => '已经完成一大半，保持这个节奏。',
      > 0 => '一步一步来，专注当下这一件。',
      _ => '从一件小事开始，让今天动起来。',
    };
  }

  @override
  String get homeMiniTaskLabel => '计划完成';

  @override
  String get homeMiniStreakLabel => '连续专注';

  @override
  String homeStreakValue(int days) => '$days 天';

  // ---------------------------------------------------------------------------
  // 番茄钟
  // ---------------------------------------------------------------------------

  @override
  String get timerStatusIdle => '准备开始';

  @override
  String get timerStatusRunning => '专注中';

  @override
  String get timerStatusFinished => '本轮已完成';

  @override
  String get timerStart => '开始专注';

  @override
  String get timerPause => '暂停';

  @override
  String get timerRestart => '再来一轮';

  @override
  String get timerResetTooltip => '重置计时';

  @override
  String timerDurationLabel(int minutes) => '$minutes 分钟专注';

  @override
  String timerDurationChip(int minutes) => '$minutes 分钟';

  @override
  String timerTaskHint({required bool running, String? title}) {
    final String task = title ?? '暂时没有待办，随意专注一会儿';
    return running ? '正在专注 · $task' : '接下来 · $task';
  }

  @override
  String get timerGiveUpTitle => '结束本轮专注？';

  @override
  String get timerGiveUpMessage => '计时会清零，本轮已专注的时间不会计入统计。';

  @override
  String get timerGiveUpConfirm => '结束';

  @override
  String get timerGiveUpCancel => '继续专注';

  @override
  String get timerFinishedMessage => '本轮专注完成，休息一下再继续。';

  @override
  String get timerModeStopwatch => '正计时';

  @override
  String get timerModeCountdown => '倒计时';

  @override
  String get timerModePomodoro => '番茄钟';

  @override
  String get timerStatusPaused => '已暂停';

  @override
  String get timerStatusBreak => '休息中';

  @override
  String get timerResume => '继续';

  @override
  String get timerFinishAction => '结束本次';

  @override
  String get timerFinishTitle => '结束本次计时？';

  @override
  String get timerFinishMessage => '结束后会记录本次专注的时长。';

  @override
  String get timerStopwatchHint => '记录实际投入的时间';

  @override
  String get timerPausedHint => '已暂停，准备好后继续。';

  @override
  String get timerModeLockedToast => '计时进行中，无法切换模式。';

  @override
  String pomodoroPhaseLabel(PomodoroPhase phase) {
    return switch (phase) {
      PomodoroPhase.work => '专注阶段',
      PomodoroPhase.shortBreak => '短休息',
      PomodoroPhase.longBreak => '长休息',
    };
  }

  @override
  String timerPomodoroRound(int done) => '已完成 $done 轮';

  @override
  String get timerStartBreak => '开始休息';

  @override
  String get timerStartLongBreak => '开始长休息';

  @override
  String get timerNextRound => '开始下一轮';

  @override
  String get timerBreakFinished => '休息结束';

  @override
  String get timerResetTitle => '重置番茄钟';

  @override
  String get timerResetCurrentPhase => '只重置本轮';

  @override
  String get timerResetAll => '整个循环重来';

  @override
  String get timerCustomDuration => '自定义';

  @override
  String get timerCustomDurationTitle => '设置倒计时时长';

  @override
  String get timerCustomDurationHint => '分钟数';

  @override
  String get timerCustomDurationInvalid => '请输入 1 到 1440 之间的分钟数';

  @override
  String get timerTaskPicker => '选择专注任务';

  @override
  String get timerNoTask => '未选择任务';

  @override
  String get timerClearTask => '不关联任务';

  @override
  String get timerTaskLockedToast => '计时进行中，无法切换任务。';

  @override
  String get timerTaskDeletedToast => '关联的任务已被删除。';

  @override
  String timerSessionSummary(String duration) => '本次专注 $duration';

  @override
  String timerSessionTask(String title) => '对应任务：$title';

  // ---------------------------------------------------------------------------
  // 计划
  // ---------------------------------------------------------------------------

  @override
  String get plansTitle => '计划';

  @override
  String get plansSubtitle => '把想做的事，放到合适的时刻';

  @override
  String get plansBackToToday => '回到今天';


  @override
  String plansProgress(int done, int total) => '$done / $total 已完成';

  @override
  String get plansEmptyTitle => '这一天还没有计划';

  @override
  String get plansEmptyMessage => '先放一件小事进来，比空想更容易开始。';

  @override
  String get plansAddEntry => '添加计划';

  @override
  String get planSheetTitle => '添加计划';

  @override
  String get planSheetHint => '要做什么？';

  @override
  String get planSheetQuadrantLabel => '放进哪个象限';

  @override
  String get planSheetSubmit => '添加';

  @override
  String get planTitleRequired => '请先写下要做什么';

  @override
  String get planAddedToast => '已添加到计划';

  @override
  String get planOverdueLabel => '已逾期';

  // ---------------------------------------------------------------------------
  // 导航与待办页
  // ---------------------------------------------------------------------------

  @override
  String get navHome => '首页';

  @override
  String get navPlans => '计划';

  @override
  String get navQuadrants => '四象限';

  @override
  String get navInbox => '收集箱';

  @override
  String get navTasks => '计时';

  @override
  String get tasksTitle => '计时';

  @override
  String get tasksSubtitle => '挑一项，点开始就专注。';

  @override
  String get tasksEmptyTitle => '还没有计时项';

  @override
  String get tasksEmptyMessage => '新建一个，比如「高数 45 分钟」。';

  @override
  String get tasksAddEntry => '新建计时项';

  @override
  String get taskSheetTitle => '新建计时项';

  @override
  String get taskSheetHint => '要专注做什么？';

  @override
  String get taskSheetSubmit => '创建';

  @override
  String get taskAddedToast => '已经加进去了。';

  @override
  String get taskEditTitle => '编辑计时项';

  @override
  String get taskEditSubmit => '保存';

  @override
  String get taskEditedToast => '已更新';

  // ----- 计划（纯日程，与待办分开）-----

  @override
  String plansCountLabel(int count) => '$count 条安排';

  @override
  String get planSheetDateLabel => '日期';

  @override
  String get planSheetTimeLabel => '时间';

  @override
  String get planSheetNoteHint => '备注（可不填）';

  @override
  String get planEditTitle => '修改计划';

  @override
  String get planEditSubmit => '保存';

  @override
  String get planEditedToast => '计划已更新。';

  @override
  String get planDeletedToast => '计划已删除。';

  @override
  String get planDeleteTitle => '删除这条计划？';

  @override
  String get planDeleteMessage => '删除后无法恢复。';


  @override
  String get taskDeleteTitle => '删除这个计时项？';

  @override
  String get taskDeleteMessage => '删除后无法恢复。';

  @override
  String get taskDeletedToast => '已删除任务';

  // ---------------------------------------------------------------------------
  // 四象限
  // ---------------------------------------------------------------------------

  @override
  String get quadrantsTitle => '四象限';

  @override
  String get quadrantsSubtitle => '分清轻重缓急，先做重要的事';

  @override
  String quadrantsTodayCount(int total) => '今日 $total 项';

  @override
  String quadrantsAllCount(int total) => '共 $total 项';

  @override
  String quadrantsDoneCount(int done) => '已完成 $done 项';

  @override
  String get quadrantsLaw => '艾森豪威尔法则';

  @override
  String quadrantName(Quadrant quadrant) => quadrant.label;

  @override
  String quadrantCaption(Quadrant quadrant) => quadrant.hint;

  @override
  String get quadrantEmpty => '暂无任务';

  // ---------------------------------------------------------------------------
  // 收集箱
  // ---------------------------------------------------------------------------

  @override
  String get inboxTitle => '收集箱';

  @override
  String get inboxSubtitle => '先把想法丢进来，稍后再整理';

  @override
  String get inboxBanner => '收集箱只负责收纳。等有空的时候，再把它们排进计划，安排到具体时间。';

  @override
  String get inboxSectionTitle => '收集内容';

  @override
  String inboxCount(int count) => '$count 条';

  @override
  String get inboxEmptyTitle => '收集箱是空的';

  @override
  String get inboxEmptyMessage => '随手记下一个念头，它就会出现在这里。';

  @override
  String get inboxHint => '想到什么就先记下来……';

  @override
  String get inboxComposerNote => '先收集，不评价';

  @override
  String get inboxSubmit => '添加';

  @override
  String get inboxAddedToast => '已收进收集箱';

  @override
  String get inboxDeletedToast => '已删除一条记录';

  @override
  String get inboxDeleteTooltip => '删除';

  @override
  String get inboxPromoteTooltip => '转为计划';

  @override
  String get inboxPromotedToast => '已转为计划。';

  // ---------------------------------------------------------------------------
  // 统计
  // ---------------------------------------------------------------------------

  @override
  String get statsTitle => '统计';

  @override
  String get statsSubtitle => '看看你的时间，去了哪里';

  @override
  String get statsTodayFocus => '今日专注';

  @override
  String get statsWeekFocus => '本周专注';

  @override
  String get statsCompletedTasks => '完成任务';

  @override
  String get statsTaskUnit => '项';

  @override
  String get statsTrendTitle => '专注趋势';

  @override
  String get statsTrendBadge => '近 7 天';

  @override
  String statsTrendAverage(String average) => '日均 $average';

  @override
  String get statsAllocationTitle => '时间分配';

  @override
  String get statsAllocationBadge => '本周';

  @override
  String statsAllocationTotal(String total) => '本周共专注 $total';

  @override
  String get statsAllocationEmpty => '还没有专注记录，先开始一段专注吧。';

  @override
  String statsCategoryMinutes(int minutes) => '$minutes 分钟';

  @override
  String get statsInsightTitle => '本周洞察';

  @override
  String get statsInsightEmpty => '本周还没有专注记录，从一次 25 分钟的专注开始吧。';

  @override
  String statsInsightTop({
    required String category,
    required String duration,
    required String share,
  }) =>
      '本周你在「$category」上投入了 $duration，占全部专注时间的 $share。继续保持这个重心。';

  // ---------------------------------------------------------------------------
  // 设置 / 关于
  // ---------------------------------------------------------------------------

  @override
  String get settingsTitle => '设置';

  @override
  String get settingsSubtitle => '偏好与关于';

  @override
  String get settingsBrandSection => '当前版本';

  @override
  String get settingsStyleSection => '表达风格';

  @override
  String get settingsStyleQuestion => '选择你喜欢的语气';

  @override
  String styleName(AppCopyStyle style) {
    return switch (style) {
      AppCopyStyle.minimal => '简约理性',
      AppCopyStyle.lazy => '摆烂文学',
    };
  }

  @override
  String styleDescription(AppCopyStyle style) {
    return switch (style) {
      AppCopyStyle.minimal => '简洁、理性、克制，不打扰你做事。',
      AppCopyStyle.lazy => '轻松、自嘲，把待办说成人话。',
    };
  }

  @override
  String stylePreview(AppCopyStyle style) {
    return switch (style) {
      AppCopyStyle.minimal => '开始专注',
      AppCopyStyle.lazy => '开始假装认真',
    };
  }

  @override
  String styleChangedToast(AppCopyStyle style) => '已切换为${styleName(style)}';

  @override
  String get settingsThemeSection => '主题';

  @override
  String get settingsThemeLight => '浅色主题';

  @override
  String get settingsThemeDark => '深色主题';

  @override
  String get settingsThemeSystem => '跟随系统';

  @override
  String get themeToLightTooltip => '切换到浅色模式';

  @override
  String get themeToDarkTooltip => '切换到深色模式';

  @override
  String get settingsAboutSection => '关于';

  @override
  String get aboutEntrySubtitle => '版本、数据与许可';

  @override
  String get aboutTitle => '关于 FocusFlow';

  @override
  String get aboutVersionLabel => '版本';

  @override
  String get aboutBuildLabel => 'Build';

  @override
  String get aboutSloganLabel => 'Slogan';

  @override
  String get aboutLocalOnly => '所有数据保存在本机，不会上传到任何服务器。';

  @override
  String get aboutPackageLabel => '应用包名';

  @override
  String get aboutBack => '返回';

  // ---------------------------------------------------------------------------
  // V0.4.0 待办计时配置
  // ---------------------------------------------------------------------------

  @override
  String get taskStartShort => '开始';

  @override
  String timerSummaryMinutes(int minutes) => '$minutes 分钟';

  @override
  String timerSummaryFocus(int minutes) => '专注 $minutes 分钟';

  @override
  String get taskEditorTimerSection => '计时方式';

  @override
  String get taskEditorCountdownLabel => '倒计时时长';

  @override
  String get taskEditorFocusLabel => '专注时长';

  @override
  String get taskEditorShortBreakLabel => '短休息';

  @override
  String get taskEditorLongBreakLabel => '长休息';

  @override
  String get taskEditorIntervalLabel => '几轮后长休息';

  @override
  String get taskEditorRoundsLabel => '专注轮数';

  @override
  String get taskEditorMinutesUnit => '分钟';

  @override
  String get taskEditorRoundsUnit => '轮';

  @override
  String taskEditorNumberInvalid(int min, int max) =>
      '请填 $min 到 $max 之间的整数';

  @override
  String get taskDuplicate => '复制';

  @override
  String get focusTimerTitle => '专注';

  @override
  String get groupsTitle => '计时集';

  @override
  String get groupsSubtitle => '把几项串起来，一个接一个地跑';

  @override
  String get groupsEmptyTitle => '还没有计时集';

  @override
  String get groupsEmptyMessage => '新建一个，把常一起做的几项放进去。';

  @override
  String get groupsAddEntry => '新建计时集';

  @override
  String get groupEditorTitle => '新建计时集';

  @override
  String get groupEditTitle => '编辑计时集';

  @override
  String get groupNameHint => '给这一组起个名字';

  @override
  String get groupItemsLabel => '计时项';

  @override
  String get groupAddItem => '添加计时项';

  @override
  String get groupPickerTitle => '选几项加进来';

  @override
  String get groupEmptyItems => '这一组还没有计时项';

  @override
  String groupCount(int count) => '$count 项';

  @override
  String groupRunning(String title, int position, int total) =>
      '「$title」· 第 $position / $total 项';

  @override
  String get groupExit => '退出';

  @override
  String get groupDeleteTitle => '删除这个计时集？';

  @override
  String get groupDeletedToast => '计时集已删除。';

  @override
  String get groupSavedToast => '计时集已保存。';

  @override
  String get groupStartBlockedToast => '先结束当前这次，再开始计时集。';

  @override
  String get groupStartAll => '连续开始';

  // ---------------------------------------------------------------------------
  // V0.5.0 追加：专注统计 / 主题配色 / 桌面名称 / 关于页
  // ---------------------------------------------------------------------------

  @override
  String get statsEntryTooltip => '专注统计';

  @override
  String get statsCumulativeTitle => '累计专注';

  @override
  String get statsTotalCountLabel => '累计次数';

  @override
  String get statsTotalDurationLabel => '累计时长';

  @override
  String get statsAverageLabel => '日均时长';

  @override
  String statsTimesValue(int count) => '$count 次';

  @override
  String get statsTodayTitle => '今天';

  @override
  String get statsTodayCountLabel => '今日次数';

  @override
  String get statsMonthCountLabel => '本月次数';

  @override
  String get statsTodayDurationLabel => '今日时长';

  @override
  String get statsRangeDay => '日';

  @override
  String get statsRangeWeek => '周';

  @override
  String get statsRangeMonth => '月';

  @override
  String get statsMonthTitle => '本月分布';

  @override
  String get statsMonthStatTitle => '月度统计';

  @override
  String get statsYearTitle => '年度统计';

  @override
  String get statsHistoryTitle => '专注记录';

  @override
  String get statsHistoryEmpty => '还没有专注记录。';

  @override
  String get statsEmptyTitle => '还没有数据';

  @override
  String get statsEmptyBody => '完成一次计时，这里就会开始记录。';

  @override
  String get statsNoRecordOnDay => '这一天没有记录';

  @override
  String get statsPrevMonth => '上个月';

  @override
  String get statsNextMonth => '下个月';

  @override
  String get statsPrevYear => '上一年';

  @override
  String get statsNextYear => '下一年';

  @override
  String get statsTodayMark => '今天';

  @override
  String statsDayLabel(int month, int day) => '$month 月 $day 日';

  @override
  String statsMonthLabel(int year, int month) => '$year 年 $month 月';

  @override
  String statsYearLabel(int year) => '$year 年';

  @override
  String get statsSessionCompleted => '已完成';

  @override
  String get statsSessionUnfinished => '未完成';

  @override
  String get statsSessionEnded => '已结束';

  @override
  String get statsSessionEarlyStop => '提前结束';

  @override
  String get statsSessionAbandoned => '中途放弃';

  @override
  String statsPomodoroRounds(int rounds) => '完成 $rounds 轮';

  @override
  String get statsFocusUntitled => '未命名专注';

  @override
  String get statsFilterAll => '全部';

  @override
  String get statsFilterWeek => '近 7 天';

  @override
  String get statsFilterMonth => '近 30 天';

  @override
  String get statsHistoryEntry => '查看全部记录';

  @override
  String get settingsThemePresetSection => '配色';

  @override
  String get settingsThemeCustom => '自定义';

  @override
  String get settingsThemeCustomTitle => '自定义主题色';

  @override
  String get settingsThemeHexHint => '#789889';

  @override
  String get settingsThemeHexInvalid => '请输入 6 位十六进制颜色，例如 #789889';

  @override
  String get settingsThemeAppliedToast => '主题色已更新';

  @override
  String themePresetName(ThemePreset preset) {
    return switch (preset) {
      ThemePreset.serene => '青瓷',
      ThemePreset.mint => '薄荷',
      ThemePreset.sky => '天青',
      ThemePreset.apricot => '暖杏',
      ThemePreset.wisteria => '藤紫',
      ThemePreset.graphite => '石墨',
    };
  }

  @override
  String get settingsStyleLauncherSection => '桌面名称与图标';

  @override
  String settingsStyleLauncherName(String name) => '桌面名称：$name';

  @override
  String get settingsStyleLauncherNote => '切换风格会同时更换桌面图标和名称。';

  @override
  String get settingsStyleLauncherDelay => '桌面图标可能要几秒才刷新。';

  @override
  String get settingsStyleLauncherFailed => '桌面入口切换失败，应用内文案已更新。';

  @override
  String get aboutDataTitle => '数据';

  @override
  String get aboutDataLocal => '所有数据保存在这台设备上。';

  @override
  String get aboutNoAccount => '不需要注册账号。';

  @override
  String get aboutNoCloud => '不依赖云端同步。';

  @override
  String get aboutLicenses => '开源许可';

  @override
  String get aboutLicensesValue => '查看';

  @override
  String get aboutStorageLabel => '数据存储';

  @override
  String get aboutStorageValue => '本机 SQLite';

  @override
  String get homeFocusGoalEditTitle => '设置今日专注目标';

  @override
  String homeFocusGoalHint(int min, int max) => '$min 到 $max 分钟';

  @override
  String get homeFocusGoalSavedToast => '目标已更新';

  @override
  String get homeFocusGoalEditTooltip => '修改今日目标';

  // ---------------------------------------------------------------------------
  // V0.6.0：新手引导 / 示例内容 / 数据管理 / 统计图表 / 月历
  // ---------------------------------------------------------------------------

  @override
  String get guideTitle => '开始第一段专注';

  @override
  String get guideStepAdd => '点击右上角 + 添加计时项';

  @override
  String get guideStepLongPress => '长按计时项，可以多选删除';

  @override
  String get guideStepStart => '点击开始按钮，进入专注计时';

  @override
  String get guideDismiss => '知道了';

  @override
  String get guideReopen => '查看使用引导';

  @override
  String get guideReopenSubtitle => '回到计时页，重新看那三步说明。';

  @override
  String get guideReopenToast => '引导已放回计时页。';

  @override
  String get settingsHelpSection => '帮助';

  @override
  String get sampleBadge => '示例';

  @override
  String get sampleGroupNote => '这是一组示例，可以改，也可以删。';

  @override
  String tasksSelectedCount(int count) => '已选 $count 项';

  @override
  String groupsSelectedCount(int count) => '已选 $count 个计时集';

  @override
  String tasksDeleteSelectedTitle(int count) => '删除选中的 $count 项？';

  @override
  String get tasksDeleteSelectedBody =>
      '计时项及其计时配置会一起删除，计时集里对它们的引用也会摘掉。';

  @override
  String tasksDeletedToast(int count) => '已删除 $count 项';

  @override
  String groupsDeleteSelectedTitle(int count) => '删除选中的 $count 个计时集？';

  @override
  String get groupsDeleteSelectedBody => '只删除分组本身，里面的计时项会保留。';

  @override
  String groupsDeletedToast(int count) => '已删除 $count 个计时集';

  @override
  String get groupDeleteAction => '删除这个计时集';

  @override
  String get dataExport => '导出数据';

  @override
  String get dataExportSubtitle => '保存一份完整备份文件';

  @override
  String get dataImport => '导入数据';

  @override
  String get dataImportSubtitle => '从备份文件整体恢复';

  @override
  String get dataDelete => '删除当前数据';

  @override
  String get dataDeleteSubtitle => '清空计时项、计划、收集箱与历史';

  @override
  String get dataDeleteTitle => '删除全部本机数据？';

  @override
  String get dataDeleteBody =>
      '将删除：\n'
      '· 所有计时项及其计时配置\n'
      '· 所有计划\n'
      '· 所有收集箱内容\n'
      '· 所有计时集及成员关系\n'
      '· 全部专注历史记录\n'
      '· 当前正在进行或暂停的计时\n\n'
      '删除后统计数据会清零，操作不可撤销。\n'
      '主题、文案风格等外观偏好会保留。';

  @override
  String get dataDeleteConfirm => '删除全部';

  @override
  String get dataDeletedToast => '本机数据已删除';

  @override
  String dataExportSaved(String fileName) => '已保存到 $fileName';

  @override
  String get dataExportCanceled => '已取消导出';

  @override
  String get dataImportPreviewTitle => '导入这份备份？';

  @override
  String dataImportPreviewTime(String time) => '备份时间：$time';

  @override
  String dataImportPreviewCounts({
    required int tasks,
    required int plans,
    required int notes,
    required int groups,
    required int sessions,
  }) {
    return '计时项 $tasks · 计划 $plans · 收集箱 $notes · '
        '计时集 $groups · 专注记录 $sessions 条';
  }

  @override
  String get dataImportWarning => '导入会整体替换本机当前数据，且不可撤销。';

  @override
  String get dataImportConfirm => '替换并导入';

  @override
  String get dataImportDone => '导入完成';

  @override
  String get dataImportCanceled => '已取消导入';

  @override
  String get dataUnavailable => '数据管理需要 SQLite 数据层，当前不可用。';

  @override
  String get statsTodayPieTitle => '今日专注分布';

  @override
  String get statsTodayPieHint => '点击色块或图例查看时长';

  @override
  String get statsOther => '其他';

  @override
  String statsSliceValue(String duration, String percent) =>
      '$duration · $percent';

  @override
  String statsPieTotal(String duration) => '今日总计 $duration';

  @override
  String get statsTodayPieEmpty => '今天还没有专注记录。';

  @override
  String get statsPeriodTitle => '本月专注时段';

  @override
  String get statsPeriodHint => '按实际开始与结束时间拆分，跨时段会分别计入';

  @override
  String statsPeriodName(DayPeriod period) {
    return switch (period) {
      DayPeriod.dawn => '凌晨',
      DayPeriod.morning => '上午',
      DayPeriod.afternoon => '下午',
      DayPeriod.evening => '晚上',
    };
  }

  @override
  String statsPeriodValue(String duration, String percent) =>
      '$duration · $percent';

  @override
  String statsPeriodTotal(String duration) => '本月总计 $duration';

  @override
  String get statsPeriodEmpty => '本月还没有专注记录。';

  @override
  String get plansCalendarExpand => '展开月历';

  @override
  String get plansCalendarCollapse => '收起月历';

  @override
  String get plansPrevMonth => '上个月';

  @override
  String get plansNextMonth => '下个月';

  @override
  String get plansCalendarToday => '今天';

  // ---------------------------------------------------------------------------
  // V1.0.0：通知栏计时与桌面小组件
  // ---------------------------------------------------------------------------

  @override
  String get notifChannelName => '计时';

  @override
  String get notifChannelDescription => '计时进行中显示当前进度，可在此暂停或结束';

  @override
  String get notifPauseAction => '暂停';

  @override
  String get notifResumeAction => '继续';

  @override
  String get notifFinishAction => '结束';

  @override
  String get notifStopwatchRunning => '正计时 · 计时中';

  @override
  String get notifCountdownRunning => '倒计时 · 计时中';

  @override
  String notifPomodoroRunning(int round) => '第 $round 轮 · 专注中';

  @override
  String get notifPomodoroBreak => '休息中';

  @override
  String notifGroupProgress(int index, int total, String title) =>
      '第 $index/$total 项 · $title';

  @override
  String notifPaused(String elapsed) => '已暂停 · 已专注 $elapsed';

  @override
  String notifRemaining(String time) => '还剩 $time';

  @override
  String get widgetTodayLabel => '今日专注';

  @override
  String widgetGoalLine(String goal, int percent) => '目标 $goal · $percent%';

  @override
  String get widgetNoGoal => '还没有设置目标';

  @override
  String get widgetIdleTitle => '还没有在计时';

  @override
  String get widgetIdleStatus => '点一下开始';

  @override
  String get widgetFreeTask => '自由专注';

  @override
  String get widgetStart => '开始';

  @override
  String get widgetOpen => '打开';

  @override
  String get widgetPlansTitle => '今日计划';

  @override
  String get widgetPlansEmpty => '今天还没有安排';

  @override
  String get widgetPlansEmptyHint => '点一下安排今天';

  @override
  String get widgetPlansAllDone => '今天的都做完了';

  @override
  String get widgetPlansDoneHint => '点一下看看今天做了什么';

  @override
  String widgetPlansMore(int count) => '还有 $count 项没做';

  @override
  String get widgetPlansFooter => '查看全部 ›';

  @override
  WebDavHelpCopy get webdavHelp => kWebDavHelpMinimal;

  @override
  String get settingsTimerSection => '计时';

  @override
  String get settingsNotificationTitle => '通知栏计时';

  @override
  String get settingsNotificationOn => '已开启';

  @override
  String get settingsNotificationOff => '未授权';

  @override
  String get settingsNotificationHint =>
      '计时进行中会在通知栏显示进度，可以直接暂停或结束。';

  @override
  String get settingsNotificationAction => '系统设置';

  @override
  String get settingsWidgetSection => '桌面小组件';

  @override
  String get settingsWidgetHint =>
      '长按桌面空白处，选择「小组件」，找到 FocusFlow 后添加。小尺寸显示当前计时，中尺寸显示今日概览。';

  @override
  String get notifPermissionTitle => '允许显示计时通知？';

  @override
  String get notifPermissionBody =>
      '开启后，计时进行中会在通知栏显示进度，可以直接暂停或结束。不允许也不影响计时。';

  @override
  String get notifPermissionAllow => '允许';

  @override
  String get notifPermissionLater => '以后再说';


  @override String get settingsSyncSection => '数据与同步';
  @override String get settingsSyncNote => '数据默认只保存在本机。启用 WebDAV 后，备份和同步数据会上传到你自己配置的服务器。';
  @override String get settingsLocalBackupTitle => '本地备份';
  @override String get settingsSyncNotConfigured => '未配置';
  @override String get syncConnectionTitle => '连接配置';
  @override String get syncOptionsTitle => '同步方式';
  @override String get syncPasswordHint => '密码保存在本机安全存储里，不会写进备份文件。';
  @override String get syncAutoSyncNote => '打开应用或回到前台时同步一次，不是实时同步。';
  @override String get syncConfigTitle => 'WebDAV 同步';

  @override String get syncHelpTooltip => '使用帮助';
  @override String get syncServerLabel => '服务器地址';
  @override String get syncUsernameLabel => '用户名';
  @override String get syncPasswordLabel => '密码';
  @override String get syncDirectoryLabel => '远端目录';
  @override String get syncDeviceNameLabel => '设备名称';
  @override String get syncTest => '测试连接';
  @override String get syncSave => '保存配置';
  @override String get syncTesting => '正在连接…';
  @override String get syncSaved => '配置已保存';
  @override String get syncTestSuccess => '连接成功';
  @override String get syncAllowHttp => '允许局域网 HTTP';
  @override String get syncAllowHttpWarning => 'HTTP 不加密，密码和数据可能被同一网络中的设备读取。建议使用 HTTPS。';
  @override String get syncAutoSync => '自动同步';
  @override String get syncAppearance => '同步外观设置';
  @override String get syncNow => '立即同步';
  @override String get syncLastSync => '最近同步';
  @override String get syncNever => '尚未同步';
  @override String get syncStatusIdle => '未同步';
  @override String get syncStatusRunning => '正在同步';
  @override String get syncStatusSuccess => '同步完成';
  @override String get syncStatusFailed => '同步失败';
  @override String get syncFailure => '失败原因';
  @override String get remoteTitle => '远端备份';
  @override String get remoteUpload => '上传备份';
  @override String get remoteRefresh => '刷新';
  @override String get remoteEmpty => '远端还没有备份';
  @override String get remoteDelete => '删除';
  @override String get remoteRestore => '恢复';
  @override String get remoteDownload => '下载';
  @override String get remoteDevice => '设备';
  @override String get remoteSize => '大小';
  @override String get remoteUpdated => '备份时间';
  @override String get remoteDeleteConfirm => '删除这份远端备份？此操作不会影响本机数据。';
  @override String get firstSyncEmptyTitle => '远端目录为空';
  @override String get firstSyncEmptyBody => '可以上传当前数据，作为第一份远端备份。';
  @override String get firstSyncRemoteTitle => '远端已有其他设备数据';
  @override String get firstSyncRemoteBody => '选择合并远端数据，或先上传本机数据。未经确认不会覆盖任何一端。';
  @override String get firstSyncMerge => '合并远端数据';
  @override String get firstSyncUploadFirst => '先上传本机数据';
  @override String syncSummary(int added, int updated, int deleted, int conflicts) => '新增 $added，更新 $updated，删除 $deleted，冲突 $conflicts';
  @override String get conflictsTitle => '同步冲突';
  @override String get conflictEmpty => '没有待处理冲突';
  @override String get conflictLocal => '本机版本';
  @override String get conflictRemote => '远端版本';
  @override String get keepLocal => '保留本机版本';
  @override String get useRemote => '使用远端版本';
  @override String get conflictResolved => '冲突已处理';
  @override String get syncErrorNetwork => '无法连接服务器，请检查地址和网络';
  @override String get syncErrorAuth => '用户名或密码不正确';
  @override String get syncErrorNotFound => '服务器或目录不存在';
  @override String get syncErrorInvalid => '远端数据格式不兼容或已损坏';
  @override String get syncErrorGeneric => '操作失败，请稍后重试';
  @override String get syncPasswordRequired => '请先填写 WebDAV 密码';
  @override String get syncResetConfig => '重置同步配置';
  @override String get syncResetConfirm => '只清除本机 WebDAV 配置和密码，不删除本地数据，也不删除远端备份。';

}
