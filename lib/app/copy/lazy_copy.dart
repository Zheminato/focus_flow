import '../../features/statistics/domain/focus_stats.dart';
import '../../features/timer/domain/pomodoro_phase.dart';
import '../../shared/models/quadrant.dart';
import '../branding/app_branding.dart';
import '../theme/theme_preset.dart';
import 'app_copy.dart';
import 'webdav_help_copy.dart';
import 'app_copy_style.dart';

/// 风格 B：摆烂文学。
///
/// 设计原则：
/// - 功能含义必须与 [MinimalCopy] 完全一致，只是换了说话方式；
/// - 语气是「有点懒、有点幽默，但办事还算靠谱的朋友」：轻松、口语化、偶尔自嘲，
///   不煽情、不强推自律、不用网络热梗堆砌；
/// - 按钮文案先保证看得懂，再谈有没有意思；
/// - 关键提示（存储失败、输入为空）沿用基类固定文案，不在这里改写；
/// - 用词节制：同一个比喻（坑、装、摆烂、摸鱼）不在全应用反复出现，
///   具体维护规则见 `lib/app/copy/README.md`。
class LazyCopy extends AppCopy {
  const LazyCopy();

  @override
  AppCopyStyle get style => AppCopyStyle.lazy;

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
      'FocusFlow 是一款承认自己专注不了太久的待办应用。'
      '既然坐不住，那就先把事记下来。记下来就算开了个头，剩下的慢慢来。';

  @override
  String get brandIntroSecondary =>
      '番茄会融化，人也会走神，但清单不会自己变短。';

  // ---------------------------------------------------------------------------
  // 通用
  // ---------------------------------------------------------------------------

  @override
  String get cancel => '算了';

  @override
  String get confirm => '行吧';

  @override
  String get undo => '拿回来';

  @override
  String get delete => '删掉';

  @override
  String get emptyInputHint => '空着可不行';

  @override
  String get taskDoneToast => '这一件，处理好了';

  @override
  String get taskUndoneToast => '改回没做';

  // ---------------------------------------------------------------------------
  // 首页
  // ---------------------------------------------------------------------------

  @override
  String greeting(int hour) {
    // 主动分行：问候语字号较大，两行均衡排版比自动换行更好看
    if (hour < 5) {
      return '这个点还醒着，\n明天有得受';
    }
    if (hour < 11) {
      return '早啊，\n今天也没睡够吧';
    }
    if (hour < 13) {
      return '中午了，\n先想好吃什么';
    }
    if (hour < 18) {
      return '下午了，\n一天里最难熬的时段';
    }
    return '晚上了，\n今天差不多就到这儿';
  }

  @override
  String get homeFocusTitle => '今天认真了多久';

  @override
  String focusGoalTag(String duration) => '说好要 $duration';

  @override
  String focusRemaining(String duration) => '再专注 $duration 就到今天的目标了';

  @override
  String get focusGoalReached => '目标到了，剩下的时间归你';

  @override
  String get homeTaskSectionTitle => '今天这几件安排';

  @override
  String get homeViewAll => '都看看';

  @override
  String get homeTaskEmptyTitle => '今天一件都没安排';

  @override
  String get homeTaskEmptyMessage => '还没安排事，先歇会儿也行。要记的时候去「计划」添一件。';

  @override
  String get homeCompletionTitle => '今天的进度';

  @override
  String homeCompletionSummary(int done, int left) =>
      left == 0 ? '全部搞定，今天就到这儿' : '搞定 $done 项 · 还剩 $left 项';

  @override
  String homeEncouragement(double progress) {
    return switch (progress) {
      >= 1 => '都做完了，剩下的时间随便用。',
      >= 0.6 => '过了大半，剩下几件不着急。',
      > 0 => '动了几件，比躺着强。',
      _ => '还没开动。挑最小的一件，先让它消失。',
    };
  }

  @override
  String get homeMiniTaskLabel => '做完几件';

  @override
  String get homeMiniStreakLabel => '连着几天';

  @override
  String homeStreakValue(int days) => '撑了 $days 天';

  // ---------------------------------------------------------------------------
  // 番茄钟
  // ---------------------------------------------------------------------------

  @override
  String get timerStatusIdle => '还没开始';

  @override
  String get timerStatusRunning => '正在专注';

  @override
  String get timerStatusFinished => '居然真的专注了？';

  @override
  String get timerStart => '开始专注';

  @override
  String get timerPause => '暂停一下';

  @override
  String get timerRestart => '再来一轮';

  /// 重置只表示「把计时归零」，与「结束本轮」是两件事，
  /// 因此这里不使用「算了，今天先这样」这类会被读成放弃的说法。
  @override
  String get timerResetTooltip => '重置计时';

  @override
  String timerDurationLabel(int minutes) => '接下来 $minutes 分钟';

  @override
  String timerDurationChip(int minutes) => '$minutes 分钟';

  @override
  String timerTaskHint({required bool running, String? title}) {
    final String task = title ?? '还没挑事，那就随便专注一下';
    return running ? '正在专注 · $task' : '接下来 · $task';
  }

  @override
  String get timerGiveUpTitle => '结束这次专注？';

  @override
  String get timerGiveUpMessage => '计时会清零，这一轮不算数。';

  @override
  String get timerGiveUpConfirm => '结束';

  @override
  String get timerGiveUpCancel => '接着做';

  @override
  String get timerFinishedMessage => '休息一下，继续摆。';

  @override
  String get timerModeStopwatch => '正计时';

  @override
  String get timerModeCountdown => '倒计时';

  @override
  String get timerModePomodoro => '番茄钟';

  @override
  String get timerStatusPaused => '先停着';

  @override
  String get timerStatusBreak => '歇着呢';

  @override
  String get timerResume => '接着来';

  @override
  String get timerFinishAction => '结束本次';

  @override
  String get timerFinishTitle => '这次就到这儿？';

  @override
  String get timerFinishMessage => '结束就把这段时间记下来。';

  @override
  String get timerStopwatchHint => '坐多久算多久';

  @override
  String get timerPausedHint => '停着呢，想好了再继续。';

  @override
  String get timerModeLockedToast => '先结束手头这轮，再换模式。';

  @override
  String pomodoroPhaseLabel(PomodoroPhase phase) {
    return switch (phase) {
      PomodoroPhase.work => '干活阶段',
      PomodoroPhase.shortBreak => '短休息',
      PomodoroPhase.longBreak => '长休息',
    };
  }

  @override
  String timerPomodoroRound(int done) => '搞定 $done 轮';

  @override
  String get timerStartBreak => '休息一下';

  @override
  String get timerStartLongBreak => '好好歇一会儿';

  @override
  String get timerNextRound => '下一轮';

  @override
  String get timerBreakFinished => '休息完了';

  @override
  String get timerResetTitle => '番茄钟重置';

  @override
  String get timerResetCurrentPhase => '只清这一轮';

  @override
  String get timerResetAll => '全部从头来';

  @override
  String get timerCustomDuration => '自己定';

  @override
  String get timerCustomDurationTitle => '这次准备专注多久';

  @override
  String get timerCustomDurationHint => '填分钟数';

  @override
  String get timerCustomDurationInvalid => '数字不太对，1 到 1440 之间';

  @override
  String get timerTaskPicker => '这次准备做哪件事';

  @override
  String get timerNoTask => '还没挑任务';

  @override
  String get timerClearTask => '先不挑';

  @override
  String get timerTaskLockedToast => '这一轮还没完，先结束再换任务。';

  @override
  String get timerTaskDeletedToast => '挑的那件事没了，这次单独记着。';

  @override
  String timerSessionSummary(String duration) => '$duration，记下了';

  @override
  String timerSessionTask(String title) => '对应「$title」';

  // ---------------------------------------------------------------------------
  // 计划
  // ---------------------------------------------------------------------------

  @override
  String get plansTitle => '计划';

  @override
  String get plansSubtitle => '先把事放这儿，什么时候做另说';

  @override
  String get plansBackToToday => '回到今天';


  @override
  String plansProgress(int done, int total) => '$done / $total 搞定了';

  @override
  String get plansEmptyTitle => '这一天还没安排';

  @override
  String get plansEmptyMessage => '空着也挺好。想起来再添。';

  @override
  String get plansAddEntry => '记一件事';

  @override
  String get planSheetTitle => '记一件事';

  @override
  String get planSheetHint => '要做什么？';

  @override
  String get planSheetQuadrantLabel => '四象限归类';

  @override
  String get planSheetQuadrantNone => '不放进四象限';

  @override
  String get planSheetSubmit => '添加';

  @override
  String get planTitleRequired => '先写点什么吧';

  @override
  String get planAddedToast => '记上了，先放着';

  @override
  String get planOverdueLabel => '这条放挺久了';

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
  String get navTasks => '开干';

  @override
  String get tasksTitle => '开干';

  @override
  String get tasksSubtitle => '想专注哪个就点哪个，用多少遍都行。';

  @override
  String get tasksEmptyTitle => '一个都没有';

  @override
  String get tasksEmptyMessage => '加一个，比如「高数 45 分钟」。';

  @override
  String get tasksAddEntry => '加个项';

  @override
  String get taskSheetTitle => '来个新项';

  @override
  String get taskSheetHint => '打算干点什么？';

  @override
  String get taskSheetSubmit => '就这么定';

  @override
  String get taskAddedToast => '记上了，跑不掉。';

  @override
  String get taskEditTitle => '改一下这项';

  @override
  String get taskEditSubmit => '就这样';

  @override
  String get taskEditedToast => '改好了';

  // ----- 计划（纯日程，与待办分开）-----

  @override
  String plansCountLabel(int count) => '$count 条安排';

  @override
  String get planSheetDateLabel => '哪天';

  @override
  String get planSheetTimeLabel => '几点';

  @override
  String get planSheetNoteHint => '补一句备注，免得到时候忘了';

  @override
  String get planEditTitle => '改一下安排';

  @override
  String get planEditSubmit => '就这样';

  @override
  String get planEditedToast => '改好了。';

  @override
  String get planDeletedToast => '这条安排删了。';

  @override
  String get planDeleteTitle => '这条安排不要了？';

  @override
  String get planDeleteMessage => '删了就没了，别的安排不受影响。';


  @override
  String get taskDeleteTitle => '这条不要了？';

  @override
  String get taskDeleteMessage => '删了就找不回来了。';

  @override
  String get taskDeletedToast => '删掉了';

  // ---------------------------------------------------------------------------
  // 四象限
  // ---------------------------------------------------------------------------

  @override
  String get quadrantsTitle => '四象限';

  @override
  String get quadrantsSubtitle => '先分清哪件真的急';

  @override
  String quadrantsTodayCount(int total) => '今日 $total 件';

  @override
  String quadrantsAllCount(int total) => '一共 $total 件';

  @override
  String quadrantsDoneCount(int done) => '完成 $done 件';

  @override
  String get quadrantsLaw => '艾森豪威尔法则';

  @override
  String get quadrantsRangeDay => '就看今天';

  @override
  String get quadrantsRangeWeek => '这一周';

  @override
  String get quadrantsRangeMonth => '这个月';

  @override
  String quadrantName(Quadrant quadrant) {
    return switch (quadrant) {
      Quadrant.urgentImportant => '天塌了',
      Quadrant.importantNotUrgent => '下次一定',
      Quadrant.urgentNotImportant => '别人让我干的',
      Quadrant.notUrgentNotImportant => '摸鱼区',
    };
  }

  /// 别名下方保留真实分类，避免玩笑盖掉象限原本含义
  @override
  String quadrantCaption(Quadrant quadrant) =>
      '${quadrant.label} · ${quadrant.hint}';

  @override
  String get quadrantEmpty => '这里还空着';

  // ---------------------------------------------------------------------------
  // 收集箱
  // ---------------------------------------------------------------------------

  @override
  String get inboxTitle => '脑子漏水收集处';

  @override
  String get inboxSubtitle => '脑子里冒出来的，先扔这儿';

  @override
  String get inboxBanner => '这里只负责收着。等有空了，再把这些排进计划里。';

  @override
  String get inboxSectionTitle => '漏出来的东西';

  @override
  String inboxCount(int count) => '$count 条';

  @override
  String get inboxEmptyTitle => '现在脑子里挺清净';

  @override
  String get inboxEmptyMessage => '这是好事，真有事的时候再来。';

  @override
  String get inboxHint => '突然想到什么了？';

  /// 与副标题分工：副标题说「先扔这儿」，这里只说不用整理
  @override
  String get inboxComposerNote => '不用整理，写下来就行';

  @override
  String get inboxSubmit => '记一条';

  @override
  String get inboxAddedToast => '收下了，之后再处理';

  @override
  String get inboxDeletedToast => '删了，当没记过';

  @override
  String get inboxDeleteTooltip => '删掉';

  @override
  String get inboxPromoteTooltip => '排进计划';

  @override
  String get inboxPromotedToast => '排进计划了。';

  // ---------------------------------------------------------------------------
  // 统计
  // ---------------------------------------------------------------------------

  @override
  String get statsTitle => '统计';

  @override
  String get statsSubtitle => '这里记录的是实际发生的专注时间';

  @override
  String get statsTodayFocus => '今日专注';

  @override
  String get statsWeekFocus => '本周专注';

  @override
  String get statsCompletedTasks => '完成任务';

  @override
  String get statsTaskUnit => '件';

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
  String statsAllocationTotal(String total) => '本周一共专注 $total';

  @override
  String get statsAllocationEmpty => '这周还没有专注记录。';

  @override
  String statsCategoryMinutes(int minutes) => '$minutes 分钟';

  @override
  String get statsInsightTitle => '本周洞察';

  @override
  String get statsInsightEmpty => '本周还没开始，图表只能先空着。';

  @override
  String statsInsightTop({
    required String category,
    required String duration,
    required String share,
  }) =>
      '本周在「$category」上花了 $duration，占了全部的 $share。';

  // ---------------------------------------------------------------------------
  // 设置 / 关于
  // ---------------------------------------------------------------------------

  @override
  String get settingsTitle => '设置';

  @override
  String get settingsSubtitle => '想怎么用，随你';

  @override
  String get settingsBrandSection => '这滩番茄';

  @override
  String get settingsStyleSection => '表达风格';

  @override
  String get settingsStyleQuestion => '今天想用什么语气？';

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
      AppCopyStyle.minimal => '一本正经，话少。适合不想被打扰的时候。',
      AppCopyStyle.lazy => '说话随便一点，事一件不落。',
    };
  }

  /// 预览示例与 [MinimalCopy] 保持同一句：
  /// 同一个风格选项无论在哪种语气下查看，示例都应该一致。
  @override
  String stylePreview(AppCopyStyle style) {
    return switch (style) {
      AppCopyStyle.minimal => '开始专注',
      AppCopyStyle.lazy => '开始假装认真',
    };
  }

  @override
  String styleChangedToast(AppCopyStyle style) =>
      '行，以后就用「${styleName(style)}」跟你说话';

  @override
  String get settingsThemeSection => '主题';

  @override
  String get settingsThemeLight => '清醒模式';

  @override
  String get settingsThemeDark => '夜间模式';

  @override
  String get settingsThemeSystem => '跟随系统';

  @override
  String get themeToLightTooltip => '切到浅色';

  @override
  String get themeToDarkTooltip => '切到深色';

  @override
  String get settingsAboutSection => '关于';

  @override
  String get aboutEntrySubtitle => '版本、数据、许可';

  @override
  String get aboutTitle => '关于这滩番茄';

  @override
  String get aboutVersionLabel => '版本';

  @override
  String get aboutBuildLabel => '构建号';

  @override
  String get aboutSloganLabel => '一句话';

  @override
  String get aboutLocalOnly => '没有云、没有账号、没有推送。数据只待在你手机里。';

  @override
  String get aboutPackageLabel => '包名';

  @override
  String get aboutBack => '回去';

  // ---------------------------------------------------------------------------
  // V0.4.0 待办计时配置
  // ---------------------------------------------------------------------------

  @override
  String get taskStartShort => '开干';

  @override
  String timerSummaryMinutes(int minutes) => '$minutes 分钟';

  @override
  String timerSummaryFocus(int minutes) => '干 $minutes 分钟';

  @override
  String get taskEditorTimerSection => '怎么计时';

  @override
  String get taskEditorCountdownLabel => '倒着数多久';

  @override
  String get taskEditorFocusLabel => '一次专注多久';

  @override
  String get taskEditorShortBreakLabel => '歇多久';

  @override
  String get taskEditorLongBreakLabel => '长歇多久';

  @override
  String get taskEditorIntervalLabel => '几轮之后长歇';

  @override
  String get taskEditorRoundsLabel => '打算干几轮';

  @override
  String get taskEditorMinutesUnit => '分钟';

  @override
  String get taskEditorRoundsUnit => '轮';

  @override
  String taskEditorNumberInvalid(int min, int max) =>
      '$min 到 $max 之间挑个数，别乱填';

  @override
  String get taskDuplicate => '再来一份';

  @override
  String get focusTimerTitle => '正经干活';

  @override
  String get groupsTitle => '一串活儿';

  @override
  String get groupsSubtitle => '几件事连着做，中间不用你操心';

  @override
  String get groupsEmptyTitle => '还没攒出一串活儿';

  @override
  String get groupsEmptyMessage => '把几件总一起干的事儿放一块，点一次就全跑完。';

  @override
  String get groupsAddEntry => '攒一串';

  @override
  String get groupEditorTitle => '攒一串';

  @override
  String get groupEditTitle => '改改这串';

  @override
  String get groupNameHint => '这串叫啥';

  @override
  String get groupItemsLabel => '里面这几项';

  @override
  String get groupAddItem => '再塞一项';

  @override
  String get groupPickerTitle => '挑几项塞进来';

  @override
  String get groupEmptyItems => '这串还空着呢';

  @override
  String groupCount(int count) => '$count 件';

  @override
  String groupRunning(String title, int position, int total) =>
      '「$title」· 第 $position / $total 件';

  @override
  String get groupExit => '不串了';

  @override
  String get groupDeleteTitle => '这串不要了？';

  @override
  String get groupDeletedToast => '删干净了。';

  @override
  String get groupSavedToast => '记下了。';

  @override
  String get groupStartBlockedToast => '手上这个还没完，等会儿再说。';

  @override
  String get groupStartAll => '一串全跑';

  // ---------------------------------------------------------------------------
  // V0.5.0 追加：专注统计 / 主题配色 / 桌面名称 / 关于页
  // ---------------------------------------------------------------------------

  @override
  String get statsEntryTooltip => '看看练了多少';

  @override
  String get statsCumulativeTitle => '一共练了多久';

  @override
  String get statsTotalCountLabel => '累计次数';

  @override
  String get statsTotalDurationLabel => '累计时长';

  @override
  String get statsAverageLabel => '平均每天';

  @override
  String statsTimesValue(int count) => '$count 次';

  @override
  String get statsTodayTitle => '今天';

  @override
  String get statsTodayCountLabel => '今天几次';

  @override
  String get statsMonthCountLabel => '这月几次';

  @override
  String get statsTodayDurationLabel => '今天多久';

  @override
  String get statsRangeDay => '日';

  @override
  String get statsRangeWeek => '周';

  @override
  String get statsRangeMonth => '月';

  @override
  String get statsMonthTitle => '这个月每天都干了啥';

  @override
  String get statsMonthStatTitle => '按月的账';

  @override
  String get statsYearTitle => '按年的账';

  @override
  String get statsHistoryTitle => '干活记录';

  @override
  String get statsHistoryEmpty => '一条记录都没有，白忙。';

  @override
  String get statsEmptyTitle => '还没开始呢';

  @override
  String get statsEmptyBody => '随便开一次计时，这里就有东西了。';

  @override
  String get statsNoRecordOnDay => '这天啥也没干';

  @override
  String get statsPrevMonth => '上个月';

  @override
  String get statsNextMonth => '下个月';

  @override
  String get statsPrevYear => '去年';

  @override
  String get statsNextYear => '明年';

  @override
  String get statsTodayMark => '今天';

  @override
  String statsDayLabel(int month, int day) => '$month 月 $day 日';

  @override
  String statsMonthLabel(int year, int month) => '$year 年 $month 月';

  @override
  String statsYearLabel(int year) => '$year 年';

  @override
  String get statsSessionCompleted => '做完了';

  @override
  String get statsSessionUnfinished => '没做完';

  @override
  String get statsSessionEnded => '收工了';

  @override
  String get statsSessionEarlyStop => '提前撤了';

  @override
  String get statsSessionAbandoned => '半路走了';

  @override
  String statsPomodoroRounds(int rounds) => '做了 $rounds 轮';

  @override
  String get statsFocusUntitled => '忘了写干啥';

  @override
  String get statsFilterAll => '全都要';

  @override
  String get statsFilterWeek => '近 7 天';

  @override
  String get statsFilterMonth => '近 30 天';

  @override
  String get statsHistoryEntry => '全都翻出来';

  @override
  String get settingsThemePresetSection => '配色';

  @override
  String get settingsThemeCustom => '自己调';

  @override
  String get settingsThemeCustomTitle => '自己挑个颜色';

  @override
  String get settingsThemeHexHint => '#789889';

  @override
  String get settingsThemeHexInvalid => '写 6 位色号，比如 #789889';

  @override
  String get settingsThemeAppliedToast => '换好了';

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
  String get settingsStyleLauncherSection => '桌面名字和图标';

  @override
  String settingsStyleLauncherName(String name) => '桌面上叫：$name';

  @override
  String get settingsStyleLauncherNote => '换风格连桌面图标一起换，不光里头变。';

  @override
  String get settingsStyleLauncherDelay => '桌面可能慢几秒才刷新，别急。';

  @override
  String get settingsStyleLauncherFailed => '桌面那个没换成，里头已经变了。';

  @override
  String get aboutDataTitle => '数据';

  @override
  String get aboutDataLocal => '数据全在这台手机上。';

  @override
  String get aboutNoAccount => '不用注册。';

  @override
  String get aboutNoCloud => '不往云上跑。';

  @override
  String get aboutLicenses => '开源许可';

  @override
  String get aboutLicensesValue => '看看';

  @override
  String get aboutStorageLabel => '数据存哪';

  @override
  String get aboutStorageValue => '手机里的 SQLite';

  @override
  String get homeFocusGoalEditTitle => '定个今日目标';

  @override
  String homeFocusGoalHint(int min, int max) => '$min 到 $max 分钟，自己看着办';

  @override
  String get homeFocusGoalSavedToast => '目标换了';

  @override
  String get homeFocusGoalEditTooltip => '改改今天的目标';

  // ---------------------------------------------------------------------------
  // V0.6.0：新手引导 / 示例内容 / 数据管理 / 统计图表 / 月历
  // ---------------------------------------------------------------------------

  @override
  String get guideTitle => '第一次来，先看三步';

  @override
  String get guideStepAdd => '右上角那个 + 号，点它加一项';

  @override
  String get guideStepLongPress => '按住某一项，可以多选删掉';

  @override
  String get guideStepStart => '点开始，之后就交给计时器';

  @override
  String get guideDismiss => '懂了';

  @override
  String get guideReopen => '再看一遍怎么用';

  @override
  String get guideReopenSubtitle => '回计时页，三步再说一遍，很快。';

  @override
  String get guideReopenToast => '放回计时页了，回去瞄一眼。';

  @override
  String get settingsHelpSection => '不会用？';

  @override
  String get sampleBadge => '样例';

  @override
  String get sampleGroupNote => '这是样例，改掉删掉都随你。';

  @override
  String tasksSelectedCount(int count) => '选了 $count 项';

  @override
  String groupsSelectedCount(int count) => '选了 $count 个计时集';

  @override
  String tasksDeleteSelectedTitle(int count) => '把这 $count 项删了？';

  @override
  String get tasksDeleteSelectedBody => '计时项和它的计时配置会一起没，计时集里的位置也一起摘掉。';

  @override
  String tasksDeletedToast(int count) => '删了 $count 项';

  @override
  String groupsDeleteSelectedTitle(int count) => '这 $count 个计时集不要了？';

  @override
  String get groupsDeleteSelectedBody => '只删分组，里面的计时项还在。';

  @override
  String groupsDeletedToast(int count) => '删了 $count 个计时集';

  @override
  String get groupDeleteAction => '删掉这个计时集';

  @override
  String get dataExport => '导出数据';

  @override
  String get dataExportSubtitle => '把家当存成一个文件';

  @override
  String get dataImport => '导入数据';

  @override
  String get dataImportSubtitle => '拿备份把现在的整体换掉';

  @override
  String get dataDelete => '清空本机数据';

  @override
  String get dataDeleteSubtitle => '计时项、计划、收集箱、历史，全清';

  @override
  String get dataDeleteTitle => '真要把本机数据全删了？';

  @override
  String get dataDeleteBody =>
      '会删掉：\n'
      '· 所有计时项和它们的计时配置\n'
      '· 所有计划\n'
      '· 收集箱里的全部内容\n'
      '· 所有计时集和成员顺序\n'
      '· 全部专注历史\n'
      '· 正在跑或暂停的计时\n\n'
      '删完统计就归零了，撤不回来。\n'
      '主题和文案风格这些外观设置会留着。';

  @override
  String get dataDeleteConfirm => '全删了';

  @override
  String get dataDeletedToast => '清干净了';

  @override
  String dataExportSaved(String fileName) => '存好了：$fileName';

  @override
  String get dataExportCanceled => '那先不导了';

  @override
  String get dataImportPreviewTitle => '要用这份备份替换吗？';

  @override
  String dataImportPreviewTime(String time) => '这份备份是 $time 存的';

  @override
  String dataImportPreviewCounts({
    required int tasks,
    required int plans,
    required int notes,
    required int groups,
    required int sessions,
  }) {
    return '计时项 $tasks 个、计划 $plans 条、收集箱 $notes 条、'
        '计时集 $groups 组、专注记录 $sessions 条';
  }

  @override
  String get dataImportWarning => '本机现在的数据会被整体换掉，换完不能反悔。';

  @override
  String get dataImportConfirm => '换掉，导入';

  @override
  String get dataImportDone => '都换好了';

  @override
  String get dataImportCanceled => '先不换了';

  @override
  String get dataUnavailable => '数据管理这会儿用不了，先进去用着。';

  @override
  String get statsTodayPieTitle => '今天的时间去哪了';

  @override
  String get statsTodayPieHint => '点色块或下面那行，看具体时长';

  @override
  String get statsOther => '零碎的';

  @override
  String statsSliceValue(String duration, String percent) =>
      '$duration，占 $percent';

  @override
  String statsPieTotal(String duration) => '今天一共 $duration';

  @override
  String get statsTodayPieEmpty => '今天还没开张，先空着。';

  @override
  String get statsPeriodTitle => '这个月几点最坐得住';

  @override
  String get statsPeriodHint => '按真实起止时间分，跨时段就分开算';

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
      '$duration，占 $percent';

  @override
  String statsPeriodTotal(String duration) => '这个月一共 $duration';

  @override
  String get statsPeriodEmpty => '这个月还一片空白。';

  @override
  String get plansCalendarExpand => '摊开整月';
  @override
  String get plansOpenCalendar => '看月历';

  @override
  String get plansCalendarCollapse => '收起来';

  @override
  String get plansPrevMonth => '上个月';

  @override
  String get plansNextMonth => '下个月';

  @override
  String get plansCalendarToday => '今天';

  // ---- V1.1.0：计划日历（只覆盖用户真会读到的几句）----

  @override
  String plansMoreCount(int count) => '还有 $count 件';

  @override
  String get plansUnscheduledTitle => '还没排的';

  @override
  String get plansUnscheduledEmpty => '没有等着排的事。';

  @override
  String get plansUnscheduledHint => '拖到日历上就算排好了';

  @override
  String get plansScheduledToast => '排上了';

  @override
  String plansMovedToast(String day) => '挪到 $day 了';

  @override
  String get plansArchivedToast => '收进归档了';

  @override
  String get plansRestoredToast => '又回来了';

  @override
  String get plansArchivedTitle => '收起来的计划';

  @override
  String get recurringScopeTitle => '这事是重复的';

  @override
  String get recurringScopeMessage => '只改这一天，还是以后每次都这样？只改这次的话，别的日子不受影响。';

  @override
  String get planSheetRepeatNone => '不重复';

  @override
  String get planSheetRemindNone => '不提醒';

  // ---------------------------------------------------------------------------
  // V1.0.0：通知栏计时与桌面小组件
  // ---------------------------------------------------------------------------

  @override
  String get notifChannelName => '计时';

  @override
  String get notifChannelDescription => '计时的时候挂在这儿，随时能掐掉';

  @override
  String get notifPauseAction => '歇会儿';

  @override
  String get notifResumeAction => '接着来';

  @override
  String get notifFinishAction => '收工';

  @override
  String get notifStopwatchRunning => '正计时 · 还在跑';

  @override
  String get notifCountdownRunning => '倒计时 · 还在跑';

  @override
  String notifPomodoroRunning(int round) => '第 $round 轮 · 还在撑';

  @override
  String get notifPomodoroBreak => '休息中，不急着回来';

  @override
  String notifGroupProgress(int index, int total, String title) =>
      '第 $index/$total 项 · $title';

  @override
  String notifPaused(String elapsed) => '已暂停 · 攒了 $elapsed';

  @override
  String notifRemaining(String time) => '还剩 $time';

  // ---- 计时结束 / 计划提醒（V1.1.0）----

  @override
  String get notifCountdownTitleFallback => '倒计时';

  @override
  String get notifPomodoroTitleFallback => '番茄钟';

  @override
  String get notifCountdownFinished => '时间到了，收工';

  @override
  String get notifWorkPhaseFinished => '这一轮熬完了，起来动动';

  @override
  String get notifBreakFinished => '歇够了，接着来';

  @override
  String planReminderLead(String minutes) => '$minutes 分钟后要开始';

  @override
  String get planReminderDue => '到点了，该干这个了';

  @override
  String get widgetTodayLabel => '今天专注了';

  @override
  String widgetGoalLine(String goal, int percent) => '目标 $goal · $percent%';

  @override
  String get widgetNoGoal => '还没定目标';

  @override
  String get widgetIdleTitle => '没在计时';

  @override
  String get widgetIdleStatus => '点一下，随时可以反悔';

  @override
  String get widgetFreeTask => '自由专注';

  @override
  String get widgetStart => '开始';

  @override
  String get widgetOpen => '进去';

  @override
  String get widgetPlansTitle => '今天还得干这些';

  @override
  String get widgetPlansEmpty => '今天啥也没排，那就躺着';

  @override
  String get widgetPlansEmptyHint => '点一下，随便排两件';

  @override
  String get widgetPlansAllDone => '今天干完了，收工';

  @override
  String get widgetPlansDoneHint => '点一下，回顾今天干了啥';

  @override
  String widgetPlansMore(int count) => '还有 $count 件没干';

  @override
  String get widgetPlansFooter => '进去瞅瞅 ›';

  @override
  WebDavHelpCopy get webdavHelp => kWebDavHelpLazy;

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
      '计时的时候通知栏挂一条，能直接点暂停或收工。';

  @override
  String get settingsNotificationAction => '系统设置';

  @override
  String get settingsWidgetSection => '桌面小组件';

  @override
  String get settingsWidgetHint =>
      '长按桌面空白处 → 小组件 → 找到 FocusFlow。小的那个显示当前计时，大的那个显示今天的情况。';

  @override
  String get notifPermissionTitle => '要不要在通知栏看着它跑？';

  @override
  String get notifPermissionBody =>
      '允许之后，计时的时候通知栏会挂一条，可以直接暂停或收工。不给也行，计时照样跑。';

  @override
  String get notifPermissionAllow => '给吧';

  @override
  String get notifPermissionLater => '算了';


  @override String get settingsSyncSection => '数据与同步';
  @override String get settingsSyncNote => '数据默认躺在本机。配好 WebDAV 后，才会同步到你自己指定的服务器。';
  @override String get settingsLocalBackupTitle => '本地留一份';
  @override String get settingsSyncNotConfigured => '还没配';
  @override String get syncConnectionTitle => '怎么连';
  @override String get syncOptionsTitle => '同步怎么跑';
  @override String get syncPasswordHint => '密码在本机放着，备份文件里不会带出去。';
  @override String get syncAutoSyncNote => '开 App 或切回来时同步一次，不是实时的。';
  @override String get syncConfigTitle => 'WebDAV 同步';

  @override String get syncHelpTooltip => '这玩意儿咋填';
  @override String get syncServerLabel => '服务器地址';
  @override String get syncUsernameLabel => '用户名';
  @override String get syncPasswordLabel => '密码';
  @override String get syncDirectoryLabel => '远端目录';
  @override String get syncDeviceNameLabel => '设备名称';
  @override String get syncTest => '测试连接';
  @override String get syncSave => '保存配置';
  @override String get syncTesting => '正在连…';
  @override String get syncSaved => '配置存好了';
  @override String get syncTestSuccess => '连上了';
  @override String get syncAllowHttp => '允许局域网 HTTP';
  @override String get syncAllowHttpWarning => 'HTTP 不加密，同一网络里的设备可能看到密码和数据。能用 HTTPS 就用 HTTPS。';
  @override String get syncAutoSync => '自动同步';
  @override String get syncAppearance => '外观设置也同步';
  @override String get syncNow => '现在同步';
  @override String get syncLastSync => '上次同步';
  @override String get syncNever => '还没同步过';
  @override String get syncStatusIdle => '没同步';
  @override String get syncStatusRunning => '同步中';
  @override String get syncStatusSuccess => '同步完了';
  @override String get syncStatusFailed => '同步没成功';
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
  @override String get remoteDeleteConfirm => '这份远端备份要删掉？本机数据不受影响。';
  @override String get firstSyncEmptyTitle => '远端目录是空的';
  @override String get firstSyncEmptyBody => '先把本机数据传上去，留个底。';
  @override String get firstSyncRemoteTitle => '远端已经有别的设备数据';
  @override String get firstSyncRemoteBody => '可以合并过来，也可以先传本机数据。没让你确认之前，哪一端都不会被覆盖。';
  @override String get firstSyncMerge => '合并远端数据';
  @override String get firstSyncUploadFirst => '先传本机数据';
  @override String get syncFirstSyncHint =>
      '云端已经有别的设备的备份了，去 设置 → WebDAV 同步 里选一下合并方式';
  @override String syncSummary(int added, int updated, int deleted, int conflicts) => '新增 $added，更新 $updated，删除 $deleted，冲突 $conflicts';
  @override String get conflictsTitle => '同步冲突';
  @override String get conflictEmpty => '没有待处理冲突';
  @override String get conflictLocal => '本机这份';
  @override String get conflictRemote => '远端那份';
  @override String get keepLocal => '保留本机';
  @override String get useRemote => '用远端那份';
  @override String get conflictResolved => '处理好了';
  @override String get syncErrorNetwork => '连不上服务器，看看地址和网络';
  @override String get syncErrorAuth => '用户名或密码不对';
  @override String get syncErrorNotFound => '服务器或目录不存在';
  @override String get syncErrorInvalid => '远端数据格式不兼容，或者已经坏了';
  @override String get syncErrorGeneric => '没成功，过会儿再试试';
  @override String get syncPasswordRequired => '先填一下 WebDAV 密码';
  @override String get syncResetConfig => '重置同步配置';
  @override String get syncResetConfirm => '只清本机的 WebDAV 配置和密码。本地数据不删，远端备份也不动。';

}
