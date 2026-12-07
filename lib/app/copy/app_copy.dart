import '../../features/statistics/domain/focus_stats.dart';
import '../../features/timer/domain/pomodoro_phase.dart';
import '../../shared/models/quadrant.dart';
import '../navigation/app_destination.dart';
import '../theme/theme_preset.dart';
import 'app_copy_style.dart';
import 'webdav_help_copy.dart';

/// 全应用文案的统一接口。
///
/// 设计原则：
/// - 页面只依赖 [AppCopy]，永远不写 `if (style == ...)`；
/// - 每一套风格都是一个独立实现（[MinimalCopy] / [LazyCopy]），
///   新增风格只需实现本接口；
/// - 与数据相关的动态文案（数量、时长、进度）以方法形式提供，
///   避免页面自行拼接时口径不一致；
/// - 涉及存储失败、权限、数据异常等关键提示的文案在基类里固定，
///   两套风格都不得改写，保证技术含义不被幽默稀释。
abstract class AppCopy {
  const AppCopy();

  /// 当前风格
  AppCopyStyle get style;

  // ---------------------------------------------------------------------------
  // 品牌
  // ---------------------------------------------------------------------------

  /// 中文名称（系统中显示的应用名）
  String get appNameCn;

  /// 英文品牌名
  String get appNameEn;

  /// 品牌 slogan
  String get slogan;

  /// 关于页的第一段介绍
  String get brandIntro;

  /// 关于页的第二段介绍（偏功能说明）
  String get brandIntroSecondary;

  // ---------------------------------------------------------------------------
  // 通用操作
  // ---------------------------------------------------------------------------

  String get cancel;

  String get confirm;

  String get undo;

  String get delete;

  /// 输入为空时的提示
  String get emptyInputHint;

  /// 任务被勾选完成后的反馈
  String get taskDoneToast;

  /// 任务被取消完成后的反馈
  String get taskUndoneToast;

  // ---------------------------------------------------------------------------
  // 首页
  // ---------------------------------------------------------------------------

  /// 根据小时返回问候语
  String greeting(int hour);

  String get homeFocusTitle;

  /// 「目标 2 小时」这类标签
  String focusGoalTag(String duration);

  /// 还差多久达成目标
  String focusRemaining(String duration);

  /// 目标已达成
  String get focusGoalReached;

  String get homeTaskSectionTitle;

  String get homeViewAll;

  String get homeTaskEmptyTitle;

  String get homeTaskEmptyMessage;

  String get homeCompletionTitle;

  /// 完成摘要：已完成 2 项 · 还剩 3 项
  String homeCompletionSummary(int done, int left);

  /// 根据完成进度给一句鼓励
  String homeEncouragement(double progress);

  String get homeMiniTaskLabel;

  String get homeMiniStreakLabel;

  /// 连续天数
  String homeStreakValue(int days);

  // ---------------------------------------------------------------------------
  // 番茄钟（首页专注卡片）
  // ---------------------------------------------------------------------------

  String get timerStatusIdle;

  String get timerStatusRunning;

  String get timerStatusFinished;

  String get timerStart;

  String get timerPause;

  String get timerRestart;

  String get timerResetTooltip;

  /// 卡片上的时长说明：25 分钟专注
  String timerDurationLabel(int minutes);

  /// 时长胶囊：25 分钟
  String timerDurationChip(int minutes);

  /// 卡片底部的任务提示
  String timerTaskHint({required bool running, String? title});

  String get timerGiveUpTitle;

  String get timerGiveUpMessage;

  String get timerGiveUpConfirm;

  String get timerGiveUpCancel;

  /// 倒计时结束后的提醒
  String get timerFinishedMessage;

  // ---------------------------------------------------------------------------
  // 计时器：模式与状态
  // ---------------------------------------------------------------------------

  /// 正计时模式名
  String get timerModeStopwatch;

  /// 倒计时模式名
  String get timerModeCountdown;

  /// 番茄钟模式名
  String get timerModePomodoro;

  /// 已暂停（与「还没开始」「正在专注」区分开）
  String get timerStatusPaused;

  /// 番茄钟的休息阶段正在走时的状态名
  ///
  /// 休息不算专注，状态区不能也写「专注中」，否则一眼看不出这段是休息。
  String get timerStatusBreak;

  /// 继续（从暂停恢复）
  String get timerResume;

  /// 结束本次计时的按钮
  String get timerFinishAction;

  /// 结束确认标题
  String get timerFinishTitle;

  /// 结束确认说明：说明结束会记录时长，与「放弃」区分
  String get timerFinishMessage;

  /// 正计时模式下的说明
  String get timerStopwatchHint;

  /// 暂停状态下的说明
  String get timerPausedHint;

  /// 计时进行中想切模式时的提示
  String get timerModeLockedToast;

  // ---------------------------------------------------------------------------
  // 计时器：番茄钟
  // ---------------------------------------------------------------------------

  /// 番茄钟当前阶段名
  String pomodoroPhaseLabel(PomodoroPhase phase);

  /// 已完成轮数：已完成 2 轮
  String timerPomodoroRound(int done);

  /// 工作结束后的按钮：开始休息
  String get timerStartBreak;

  /// 工作结束后的按钮：开始长休息
  String get timerStartLongBreak;

  /// 休息结束后的按钮：开始下一轮
  String get timerNextRound;

  /// 休息结束的状态名
  String get timerBreakFinished;

  /// 重置番茄钟的弹窗标题（需要区分重置本轮与重置整个循环）
  String get timerResetTitle;

  /// 只重置当前这一轮
  String get timerResetCurrentPhase;

  /// 重置整个番茄钟循环（轮数清零）
  String get timerResetAll;

  // ---------------------------------------------------------------------------
  // 计时器：自定义倒计时时长
  // ---------------------------------------------------------------------------

  /// 时长胶囊里的「自定义」
  String get timerCustomDuration;

  /// 自定义时长弹窗标题
  String get timerCustomDurationTitle;

  /// 自定义时长输入框提示
  String get timerCustomDurationHint;

  /// 自定义时长非法时的错误提示（必须写清合法范围）
  String get timerCustomDurationInvalid;

  // ---------------------------------------------------------------------------
  // 计时器：关联待办
  // ---------------------------------------------------------------------------

  /// 选择专注任务的弹窗标题
  String get timerTaskPicker;

  /// 未关联任务
  String get timerNoTask;

  /// 取消关联
  String get timerClearTask;

  /// 计时进行中想换任务时的提示
  String get timerTaskLockedToast;

  /// 关联的任务被删除时的提示
  String get timerTaskDeletedToast;

  /// 结束后的结果：本次专注 25 分钟
  String timerSessionSummary(String duration);

  /// 结束后的结果：对应的任务
  String timerSessionTask(String title);

  // ---------------------------------------------------------------------------
  // 底部导航
  // ---------------------------------------------------------------------------

  String get navHome;

  String get navPlans;

  String get navQuadrants;

  String get navInbox;

  String get navTasks;

  /// 导航项的显示名
  String navLabel(AppDestination destination) {
    return switch (destination) {
      AppDestination.home => navHome,
      AppDestination.plans => navPlans,
      AppDestination.quadrants => navQuadrants,
      AppDestination.inbox => navInbox,
      AppDestination.tasks => navTasks,
    };
  }

  // ---------------------------------------------------------------------------
  // 待办页（一个纯粹的任务清单，与计划互不相关）
  // ---------------------------------------------------------------------------

  String get tasksTitle;

  String get tasksSubtitle;

  String get tasksEmptyTitle;

  String get tasksEmptyMessage;

  String get tasksAddEntry;

  /// 新建待办弹窗标题
  String get taskSheetTitle;

  /// 新建待办弹窗的输入提示
  String get taskSheetHint;

  /// 新建待办弹窗的保存按钮
  String get taskSheetSubmit;

  /// 新增成功反馈
  String get taskAddedToast;

  // ---------------------------------------------------------------------------
  // 计划页
  // ---------------------------------------------------------------------------

  String get plansTitle;

  String get plansSubtitle;

  String get plansBackToToday;

  /// 2 / 5 已完成
  String plansProgress(int done, int total);

  String get plansEmptyTitle;

  String get plansEmptyMessage;

  String get plansAddEntry;

  String get planSheetTitle;

  String get planSheetHint;

  String get planSheetQuadrantLabel;

  String get planSheetSubmit;

  String get planTitleRequired;

  String get planAddedToast;

  /// 逾期标记文案。
  /// 预留：当前版本按日期分组展示，尚未引入逾期判定逻辑，
  /// 后续接入真实日期比较时直接复用这条文案即可。
  String get planOverdueLabel;

  /// 编辑已有待办的弹窗标题
  String get taskEditTitle;

  /// 编辑弹窗的保存按钮
  String get taskEditSubmit;

  /// 保存成功反馈
  String get taskEditedToast;

  // ----- 计划（纯日程，与待办分开）-----

  /// 这一天有几条安排：3 条安排
  String plansCountLabel(int count);

  /// 计划日期标签
  String get planSheetDateLabel;

  /// 计划时间标签
  String get planSheetTimeLabel;

  /// 计划备注输入提示
  String get planSheetNoteHint;

  /// 编辑已有计划的弹窗标题
  String get planEditTitle;

  /// 编辑计划的保存按钮
  String get planEditSubmit;

  /// 计划修改成功反馈
  String get planEditedToast;

  /// 计划删除成功反馈
  String get planDeletedToast;

  /// 计划删除确认标题
  String get planDeleteTitle;

  /// 计划删除确认说明（要讲清只删计划、不影响待办）
  String get planDeleteMessage;

  /// 删除确认标题
  String get taskDeleteTitle;

  /// 删除确认说明（必须讲清不可恢复）
  String get taskDeleteMessage;

  /// 删除成功反馈
  String get taskDeletedToast;

  // ---------------------------------------------------------------------------
  // 四象限
  // ---------------------------------------------------------------------------

  String get quadrantsTitle;

  String get quadrantsSubtitle;

  String quadrantsTodayCount(int total);

  /// 四象限按全部日期展示计划时的总数标签（不含「今日」二字）
  String quadrantsAllCount(int total);

  String quadrantsDoneCount(int done);

  String get quadrantsLaw;

  /// 象限标题（摆烂风格下是别名）
  String quadrantName(Quadrant quadrant);

  /// 象限标题下方的小字：保留真实分类含义
  String quadrantCaption(Quadrant quadrant);

  String get quadrantEmpty;

  // ---------------------------------------------------------------------------
  // 收集箱
  // ---------------------------------------------------------------------------

  String get inboxTitle;

  String get inboxSubtitle;

  String get inboxBanner;

  String get inboxSectionTitle;

  String inboxCount(int count);

  String get inboxEmptyTitle;

  String get inboxEmptyMessage;

  String get inboxHint;

  String get inboxComposerNote;

  String get inboxSubmit;

  String get inboxAddedToast;

  String get inboxDeletedToast;

  String get inboxDeleteTooltip;

  /// 把一条随手记的笔记整理成计时项
  String get inboxPromoteTooltip;

  String get inboxPromotedToast;

  // ---------------------------------------------------------------------------
  // 统计
  // ---------------------------------------------------------------------------

  String get statsTitle;

  String get statsSubtitle;

  String get statsTodayFocus;

  String get statsWeekFocus;

  String get statsCompletedTasks;

  /// 完成任务的数量单位（项 / 个）
  String get statsTaskUnit;

  String get statsTrendTitle;

  String get statsTrendBadge;

  /// 日均 1 小时 20 分
  String statsTrendAverage(String average);

  String get statsAllocationTitle;

  String get statsAllocationBadge;

  /// 本周共专注 8 小时
  String statsAllocationTotal(String total);

  String get statsAllocationEmpty;

  /// 分类时长：35 分钟
  String statsCategoryMinutes(int minutes);

  String get statsInsightTitle;

  String get statsInsightEmpty;

  /// 本周洞察正文
  String statsInsightTop({
    required String category,
    required String duration,
    required String share,
  });

  // ---------------------------------------------------------------------------
  // 设置
  // ---------------------------------------------------------------------------

  String get settingsTitle;

  String get settingsSubtitle;

  String get settingsBrandSection;

  String get settingsStyleSection;

  String get settingsStyleQuestion;

  /// 风格名称（两套风格下名称一致，便于用户建立稳定认知）
  String styleName(AppCopyStyle style);

  /// 风格的简短介绍
  String styleDescription(AppCopyStyle style);

  /// 风格的一句话示例，用于设置页预览
  String stylePreview(AppCopyStyle style);

  /// 切换风格后的反馈
  String styleChangedToast(AppCopyStyle style);

  String get settingsThemeSection;

  String get settingsThemeLight;

  String get settingsThemeDark;

  String get settingsThemeSystem;

  /// 主题切换按钮的提示（当前为深色时）
  String get themeToLightTooltip;

  /// 主题切换按钮的提示（当前为浅色时）
  String get themeToDarkTooltip;

  String get settingsAboutSection;

  String get aboutEntrySubtitle;

  // ---------------------------------------------------------------------------
  // 关于页
  // ---------------------------------------------------------------------------

  String get aboutTitle;

  String get aboutVersionLabel;

  /// Build 号（与 version 里 `+` 后面那段一致）
  String get aboutBuildLabel;

  String get aboutSloganLabel;

  String get aboutLocalOnly;

  /// 包名一栏的标签
  String get aboutPackageLabel;

  /// 关于页的操作按钮：返回
  String get aboutBack;

  // ---------------------------------------------------------------------------
  // V0.4.0 待办计时配置
  // ---------------------------------------------------------------------------

  /// 待办卡片上的开始按钮（窄，不占地方）
  String get taskStartShort;

  /// 待办卡片上的倒计时摘要：45 分钟
  String timerSummaryMinutes(int minutes);

  /// 待办卡片上的番茄钟摘要：专注 25 分钟
  String timerSummaryFocus(int minutes);

  /// 编辑界面里的分组标题：计时方式
  String get taskEditorTimerSection;

  /// 倒计时时长标签
  String get taskEditorCountdownLabel;

  /// 番茄钟：专注时长标签
  String get taskEditorFocusLabel;

  /// 番茄钟：短休息标签
  String get taskEditorShortBreakLabel;

  /// 番茄钟：长休息标签
  String get taskEditorLongBreakLabel;

  /// 番茄钟：几轮后长休息标签
  String get taskEditorIntervalLabel;

  /// 番茄钟：专注轮数标签
  String get taskEditorRoundsLabel;

  /// 分钟单位
  String get taskEditorMinutesUnit;

  /// 轮数单位
  String get taskEditorRoundsUnit;

  /// 数字输入越界的提示，必须写清合法范围
  String taskEditorNumberInvalid(int min, int max);

  /// 菜单里的「复制」：复制出一条同名同配置的新待办
  String get taskDuplicate;

  // ---------------------------------------------------------------------------
  // 计时集
  // ---------------------------------------------------------------------------

  /// 全屏专注页的标题
  String get focusTimerTitle;

  String get groupsTitle;

  String get groupsSubtitle;

  String get groupsEmptyTitle;

  String get groupsEmptyMessage;

  String get groupsAddEntry;

  /// 新建计时集的编辑器标题
  String get groupEditorTitle;

  /// 编辑已有计时集的编辑器标题
  String get groupEditTitle;

  String get groupNameHint;

  /// 编辑器里「这一组包含哪些计时项」的分区标题
  String get groupItemsLabel;

  String get groupAddItem;

  String get groupPickerTitle;

  String get groupEmptyItems;

  /// 一组里有多少项
  String groupCount(int count);

  /// 计时集运行横幅：组名 + 第几项 / 共几项（措辞不写「正在跑」这类过程描述）
  String groupRunning(String title, int position, int total);

  String get groupExit;

  String get groupDeleteTitle;

  String get groupDeletedToast;

  String get groupSavedToast;

  /// 已有计时在跑，不能开始计时集
  String get groupStartBlockedToast;

  /// 「连续开始」整组（区别于每项右侧单独的「开始」）
  String get groupStartAll;

  // ---------------------------------------------------------------------------
  // V0.5.0 追加：专注统计 / 主题配色 / 桌面名称 / 关于页
  // ---------------------------------------------------------------------------

  /// 计时页右上角统计入口的提示
  String get statsEntryTooltip;

  String get statsCumulativeTitle;

  String get statsTotalCountLabel;

  String get statsTotalDurationLabel;

  String get statsAverageLabel;

  /// 次数的统一写法：12 次
  String statsTimesValue(int count);

  String get statsTodayTitle;

  String get statsTodayCountLabel;

  /// 本月专注次数（月度卡片用）
  String get statsMonthCountLabel;

  String get statsTodayDurationLabel;

  /// 分布卡片的分段：日 / 周 / 月
  String get statsRangeDay;

  String get statsRangeWeek;

  String get statsRangeMonth;

  String get statsMonthTitle;

  String get statsMonthStatTitle;

  String get statsYearTitle;

  String get statsHistoryTitle;

  String get statsHistoryEmpty;

  String get statsEmptyTitle;

  String get statsEmptyBody;

  String get statsNoRecordOnDay;

  String get statsPrevMonth;

  String get statsNextMonth;

  String get statsPrevYear;

  String get statsNextYear;

  /// 今天（日历卡片上的标注）
  String get statsTodayMark;

  /// 12 月 1 日
  String statsDayLabel(int month, int day);

  /// 2026 年 12 月
  String statsMonthLabel(int year, int month);

  /// 2026 年
  String statsYearLabel(int year);

  /// 完成 / 未完成
  String get statsSessionCompleted;

  String get statsSessionUnfinished;

  /// 正计时结束（没有目标，谈不上完成或未完成）
  String get statsSessionEnded;

  /// 倒计时 / 番茄钟没做满就结束
  String get statsSessionEarlyStop;

  /// 番茄钟工作阶段中途放弃或重置
  String get statsSessionAbandoned;

  /// 番茄钟完成 3 轮
  String statsPomodoroRounds(int rounds);

  /// 没有关联任务时的历史标题
  String get statsFocusUntitled;

  /// 历史页的时间筛选：全部 / 近 7 天 / 近 30 天
  String get statsFilterAll;

  String get statsFilterWeek;

  String get statsFilterMonth;

  /// 早于当前范围时的提示：更早还有记录，去历史里看
  String get statsHistoryEntry;

  // ---- 主题配色 ----

  String get settingsThemePresetSection;

  String get settingsThemeCustom;

  String get settingsThemeCustomTitle;

  String get settingsThemeHexHint;

  String get settingsThemeHexInvalid;

  String get settingsThemeAppliedToast;

  /// 预设名称
  String themePresetName(ThemePreset preset);

  // ---- 文案风格与桌面名称 ----

  String get settingsStyleLauncherSection;

  /// 桌面名称：坐看云起时
  String settingsStyleLauncherName(String name);

  String get settingsStyleLauncherNote;

  /// 切换后桌面图标可能要几秒才刷新
  String get settingsStyleLauncherDelay;

  /// 桌面入口切换失败
  String get settingsStyleLauncherFailed;

  // ---- 关于页 ----

  String get aboutDataTitle;

  String get aboutDataLocal;

  String get aboutNoAccount;

  String get aboutNoCloud;

  String get aboutLicenses;

  String get aboutLicensesValue;

  String get aboutStorageLabel;

  String get aboutStorageValue;

  // ---- 首页今日专注目标 ----

  String get homeFocusGoalEditTitle;

  String homeFocusGoalHint(int min, int max);

  String get homeFocusGoalSavedToast;

  String get homeFocusGoalEditTooltip;

  // ---------------------------------------------------------------------------
  // V0.6.0 追加：新手引导 / 示例内容 / 数据管理 / 统计图表 / 月历
  // ---------------------------------------------------------------------------

  /// 计时页首次引导的标题
  String get guideTitle;

  /// 引导第一步：添计计时项
  String get guideStepAdd;

  /// 引导第二步：长按编辑或删除
  String get guideStepLongPress;

  /// 引导第三步：开始计时
  String get guideStepStart;

  /// 关闭引导
  String get guideDismiss;

  /// 设置页重新查看引导的入口
  String get guideReopen;

  /// 设置页引导入口下面的一行说明
  String get guideReopenSubtitle;

  /// 点了入口之后的提示：引导已经放回计时页
  String get guideReopenToast;

  /// 设置页「帮助」分区标题
  String get settingsHelpSection;

  /// 示例内容的角标
  String get sampleBadge;

  /// 示例计时集下方的一行说明
  String get sampleGroupNote;

  // ---- 长按多选删除 ----

  /// 已选 3 项
  String tasksSelectedCount(int count);

  /// 已选 2 个计时集
  String groupsSelectedCount(int count);

  /// 删除选中的 3 项？
  String tasksDeleteSelectedTitle(int count);

  /// 多选删除说明：只删计时项，计时集里的引用一起摘掉
  String get tasksDeleteSelectedBody;

  String tasksDeletedToast(int count);

  /// 删除选中的 2 个计时集？
  String groupsDeleteSelectedTitle(int count);

  /// 多选删除计时集的说明：只删分组，不动计时项
  String get groupsDeleteSelectedBody;

  String groupsDeletedToast(int count);

  /// 计时集编辑器底部的删除按钮
  String get groupDeleteAction;

  // ---- 数据管理 ----
  //
  // V1.0.0 起设置页把「云端同步 / 本地备份 / 删除数据」合成一个
  // 「数据与同步」区块，原来单独的一层「数据管理」标题不再需要。

  String get dataExport;

  String get dataExportSubtitle;

  String get dataImport;

  String get dataImportSubtitle;

  String get dataDelete;

  String get dataDeleteSubtitle;

  String get dataDeleteTitle;

  /// 删除前的完整说明：删什么、不可撤销、什么会保留
  String get dataDeleteBody;

  String get dataDeleteConfirm;

  String get dataDeletedToast;

  /// 导出成功：已保存到 xxx
  String dataExportSaved(String fileName);

  String get dataExportCanceled;

  /// 导入预览标题
  String get dataImportPreviewTitle;

  /// 备份时间
  String dataImportPreviewTime(String time);

  /// 备份里的数据量
  String dataImportPreviewCounts({
    required int tasks,
    required int plans,
    required int notes,
    required int groups,
    required int sessions,
  });

  /// 导入会整体替换本机数据
  String get dataImportWarning;

  String get dataImportConfirm;

  String get dataImportDone;

  String get dataImportCanceled;

  /// 数据层不可用时的说明（例如旧版迁移失败、回落到旧存储）
  String get dataUnavailable;

  // ---- 统计图表 ----

  String get statsTodayPieTitle;

  String get statsTodayPieHint;

  /// Top 5 之后合并出来的那一块
  String get statsOther;

  /// 饼图/图例里的一项：时长 · 占比
  String statsSliceValue(String duration, String percent);

  /// 今日总计
  String statsPieTotal(String duration);

  String get statsTodayPieEmpty;

  String get statsPeriodTitle;

  String get statsPeriodHint;

  /// 时段展示名
  String statsPeriodName(DayPeriod period);

  String statsPeriodValue(String duration, String percent);

  String statsPeriodTotal(String duration);

  String get statsPeriodEmpty;

  // ---- 计划月历 ----

  String get plansCalendarExpand;

  String get plansCalendarCollapse;

  String get plansPrevMonth;

  String get plansNextMonth;

  String get plansCalendarToday;

  // ---------------------------------------------------------------------------
  // 关键提示（固定文案，不参与风格切换）
  // ---------------------------------------------------------------------------

  /// 本地存储不可用：这类信息必须准确传达技术含义，
  /// 因此所有风格共用同一段文字，不做任何玩笑化改写。
  String get errorStorageUnavailable => '本地存储不可用，本次修改可能不会被保存。';

  /// 输入内容为空（与 [emptyInputHint] 相比，这条固定用于表单校验）
  String get errorEmptyInput => '内容不能为空，请填写后再提交。';

  /// 备份文件不是 FocusFlow 的格式
  String get errorBackupInvalid => '这不是有效的 FocusFlow 备份文件。';

  /// 备份来自更新 / 更旧的数据格式
  String get errorBackupIncompatible => '备份来自不兼容的版本，请升级应用后再试。';

  /// 备份内容损坏（字段缺失、类型错误、外键对不上）
  String get errorBackupCorrupt => '备份内容损坏或字段不完整，本机数据没有被修改。';

  /// 读取备份文件失败
  String get errorBackupReadFailed => '读取备份文件失败，请重新选择。';

  /// 导出失败
  String get errorBackupExportFailed => '导出失败，本机数据没有受到任何影响。';

  /// 删除数据失败（事务已回滚）
  String get errorDataDeleteFailed => '删除失败，数据已回滚，没有被修改。';

  /// 导入写入失败（事务已回滚）
  String get errorBackupImportFailed => '导入失败，本机原有数据没有被修改。';
  String get backupCommittedRefreshFailed =>
      '备份数据已写入，但界面未完全刷新。请重新打开软件再核对，不要重复导入。';

  // ---------------------------------------------------------------------------
  // V1.0.0：通知栏计时与桌面小组件
  // ---------------------------------------------------------------------------

  /// 通知渠道名称（系统设置里能看到这个名字）
  String get notifChannelName;

  String get notifChannelDescription;

  String get notifPauseAction;

  String get notifResumeAction;

  String get notifFinishAction;

  /// 正计时进行中
  String get notifStopwatchRunning;

  /// 倒计时进行中
  String get notifCountdownRunning;

  /// 番茄钟工作阶段：第几轮
  String notifPomodoroRunning(int round);

  /// 番茄钟休息阶段
  String get notifPomodoroBreak;

  /// 计时集进度：第几项 / 共几项 / 组名
  String notifGroupProgress(int index, int total, String title);

  /// 暂停：已经专注多久
  String notifPaused(String elapsed);

  /// 倒计时还剩多久
  String notifRemaining(String time);

  // ---- 桌面小组件 ----

  String get widgetTodayLabel;

  /// 目标与完成比例
  String widgetGoalLine(String goal, int percent);

  /// 还没设置每日目标时的占位：组件上不能留一行空白
  String get widgetNoGoal;

  String get widgetIdleTitle;

  String get widgetIdleStatus;

  /// 没有关联计时项时的名称
  String get widgetFreeTask;

  String get widgetStart;

  String get widgetOpen;

  // ---- 桌面小组件：今日计划 ----

  String get widgetPlansTitle;

  /// 今天一条计划都没有
  String get widgetPlansEmpty;

  /// 空状态下面那行小字：告诉用户这块可以点
  String get widgetPlansEmptyHint;

  /// 有计划，但都做完了
  String get widgetPlansAllDone;

  /// 全做完时下面那行小字
  String get widgetPlansDoneHint;

  /// 未完成的条数超过组件能显示的行数时，最后一行用它兜住
  String widgetPlansMore(int count);

  /// 组件底部的出口：点整块进计划页
  String get widgetPlansFooter;

  // ---- WebDAV 配置帮助 ----

  /// 教程弹窗的整段文案（步骤、注意事项、语气）
  WebDavHelpCopy get webdavHelp;

  // ---- 设置：计时 / 通知 / 小组件 ----

  String get settingsTimerSection;

  String get settingsNotificationTitle;

  String get settingsNotificationOn;

  String get settingsNotificationOff;

  String get settingsNotificationHint;

  String get settingsNotificationAction;

  String get settingsWidgetSection;

  String get settingsWidgetHint;

  // ---- 通知权限说明（第一次用到时才弹） ----

  String get notifPermissionTitle;

  String get notifPermissionBody;

  String get notifPermissionAllow;

  String get notifPermissionLater;

  // V1.0.0 WebDAV / 多设备同步
  String get settingsSyncSection;
  String get settingsSyncNote;

  /// 设置页「数据与同步」区块内的本地备份标题与说明
  String get settingsLocalBackupTitle;
  String get settingsSyncNotConfigured;
  String get syncConfigTitle;

  /// 帮助按钮的无障碍提示
  String get syncHelpTooltip;
  String get syncConnectionTitle;
  String get syncOptionsTitle;
  String get syncPasswordHint;
  String get syncAutoSyncNote;
  String get syncServerLabel;
  String get syncUsernameLabel;
  String get syncPasswordLabel;
  String get syncDirectoryLabel;
  String get syncDeviceNameLabel;
  String get syncTest;
  String get syncSave;
  String get syncTesting;
  String get syncSaved;
  String get syncTestSuccess;
  String get syncAllowHttp;
  String get syncAllowHttpWarning;
  String get syncAutoSync;
  String get syncAppearance;
  String get syncNow;
  String get syncLastSync;
  String get syncNever;
  String get syncStatusIdle;
  String get syncStatusRunning;
  String get syncStatusSuccess;
  String get syncStatusFailed;
  String get syncFailure;
  String get remoteTitle;
  String get remoteUpload;
  String get remoteRefresh;
  String get remoteEmpty;
  String get remoteDelete;
  String get remoteRestore;
  String get remoteDownload;
  String get remoteDevice;
  String get remoteSize;
  String get remoteUpdated;
  String get remoteDeleteConfirm;
  String get firstSyncEmptyTitle;
  String get firstSyncEmptyBody;
  String get firstSyncRemoteTitle;
  String get firstSyncRemoteBody;
  String get firstSyncMerge;
  String get firstSyncUploadFirst;
  String syncSummary(int added, int updated, int deleted, int conflicts);
  String get conflictsTitle;
  String get conflictEmpty;
  String get conflictLocal;
  String get conflictRemote;
  String get keepLocal;
  String get useRemote;
  String get conflictResolved;
  String get syncErrorNetwork;
  String get syncErrorAuth;
  String get syncErrorNotFound;
  String get syncErrorInvalid;
  String get syncErrorGeneric;
  String get syncPasswordRequired;
  String get syncResetConfig;
  String get syncResetConfirm;
}
