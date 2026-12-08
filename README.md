# FocusFlow

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**专注不了一点**

FocusFlow 是一款基于 Flutter 开发的个人时间管理与专注计时应用，支持任务管理、计划安排、四象限、番茄钟、专注统计和 WebDAV 多设备同步。

当前正式版本：**Android V1.1.1（1.1.1+10）**，发布日期 2026-12-08。

A Flutter-based personal focus and time management app.

---

## 下载与安装

### Android

- 最新版本下载页：<https://github.com/Zheminato/focus_flow/releases/latest>
- 推荐文件：`FocusFlow-1.1.1-Android-arm64.apk`（arm64-v8a，适用于绝大多数近年的 Android 手机与平板）
- 系统要求：Android 7.0（API 24）及以上
- 安装步骤：
  1. 下载上面的 APK 到 Android 设备；
  2. 点击安装，若系统提示「禁止安装未知来源应用」，在系统设置里为浏览器或文件管理器临时开启该权限；
  3. 已安装 V1.0.0 的用户可直接覆盖升级，本地数据保留。

本应用未上架 Google Play，仅通过 GitHub Releases 分发。仓库不提供其他渠道的安装包，也不提供 iOS 版本。

### Windows

Windows V1.0.0 提供桌面日历、计划与四象限、专注计时、迷你计时窗和全局快记。支持 Windows 10 22H2 / Windows 11（x64），提供安装版和免安装便携版。

- [Windows 源码（windows 分支）](https://github.com/Zheminato/focus_flow/tree/windows)
- [Windows V1.0.0 下载与系统要求](https://github.com/Zheminato/focus_flow/releases/tag/windows-v1.0.0)
- [Windows 实拍截图](https://github.com/Zheminato/focus_flow/tree/windows-v1.0.0/docs/screenshots/windows)

---

## 软件截图

| 计划 | 全屏月历 |
| --- | --- |
| <img src="docs/screenshots/android/v1.1.0/01-plans-collapsed.png" width="260" /> | <img src="docs/screenshots/android/v1.1.0/03-calendar-month.png" width="260" /> |

| 计时 | 平板计划页 |
| --- | --- |
| <img src="docs/screenshots/android/v1.1.0/04-timer.png" width="260" /> | <img src="docs/screenshots/tablet/v1.1.0/01-plans.png" width="420" /> |

其他页面：

| 首页 | 全屏专注 |
| --- | --- |
| <img src="docs/screenshots/android/home/01-home.png" width="260" /> | <img src="docs/screenshots/android/timer/02-timer-focus.png" width="260" /> |

| 四象限 | 收集箱 |
| --- | --- |
| <img src="docs/screenshots/android/quadrants/01-quadrants.png" width="260" /> | <img src="docs/screenshots/android/inbox/01-inbox.png" width="260" /> |

| 统计 | 设置 |
| --- | --- |
| <img src="docs/screenshots/android/statistics/01-statistics.png" width="260" /> | <img src="docs/screenshots/android/settings/01-settings.png" width="260" /> |

> 截图取自 Android 真机与平板，未做界面修改；不包含桌面、状态栏个人信息与其他应用。按项目约定，WebDAV 配置页不提供截图；其余开发与测试过程截图不随仓库分发。

---

## 功能

### 首页

- 今日专注时长与今日目标进度。
- 今日计划概览，未完成的计划按时间排在前面。
- 连续专注天数与今日完成情况。

### 计时

- 三种计时模式：正计时、倒计时、番茄钟。
- 计时集：多个计时项按顺序串起来，一次开始连着往下跑，同一项可以重复出现。
- 每个计时项可以有自己的模式与时长；计时开始后配置快照冻结，运行中改配置不影响本次。
- 计时模板：内置「普通学习 25 分钟」「深度工作 50 分钟」「短时阅读 15 分钟」，可自建、编辑、复用。
- 计时项标签：与计划标签相互独立，各用一套。
- 通知栏计时：前台服务承载，进度、暂停、结束都可以在通知栏完成；暂停时撤掉前台身份但保留通知。
- Android 桌面小组件：2×2 当前计时、4×2 今日概览、4×2 今日计划。

### 计划

- 计划创建、编辑、完成，可设时间与备注。
- **四象限归类**：新建计划时在弹窗底部选择「不加入四象限」或四个象限之一，默认不加入；编辑时可改归类或移出四象限，重复计划沿用现有的「仅本次 / 整个系列」规则。
- 折叠月历快速切日期，有计划的日期下方打点，选完自动收起。
- 全屏日历支持**月 / 周 / 三天**三种视图；月视图格子里直接显示当天计划，周视图是 0:00–24:00 时间轴。
- 日历内直接编辑：点击编辑、拖动改日期、拖动改开始时间、拖底边调时长、长按空白新建、未安排任务拖入日历。
- 重复计划：每天、每隔 N 天、每周指定星期、每隔 N 周、每月指定日期、每隔 N 个月，可设结束日期；修改时区分「仅本次」与「整个系列」。
- 月末夹取：每月 29 / 30 / 31 日遇到短月夹到当月最后一天，下一有效月份恢复原日期。
- 标签、名称搜索、多标签筛选、按创建时间 / 名称 / 最近使用排序与正倒序。
- 归档与恢复，归档不删除历史计时记录。
- 计划提醒：开始前提醒（5 / 10 / 15 / 30 / 60 分钟或自定义）与到期提醒，可全局或单条关闭。

### 四象限

- 按「重要 / 紧急」四象限管理计划，先分清轻重缓急。
- **今天 / 本周 / 本月**三种范围切换，只看当前这段要处理的事；切换旁边直接写出区间（`12月8日 · 星期一`、`12月8日 – 12月14日`、`2026年12月`）。
- 已完成的计划沉到该象限末尾并保留删除线，不挡在待办中间。
- 同一重复系列在一个范围内只出现一条（取最早未完成的那一期），「每天」的计划不会把月视图刷满；过去的与未来的周期仍在日历里查看。
- 未安排任务在所有范围里都保留，方便先给它定优先级。

### 收集箱

- 随手记录想法与待整理事项，之后再整理成计划或计时项。

### 统计

- 累计专注次数与时长、今日专注。
- 今日专注分布（按任务）。
- 专注趋势：日 / 周 / 月。
- 月度时段分布与专注历史记录。

### 数据管理

- SQLite 本地存储，默认不上传任何数据。
- JSON 备份导入导出（整体替换，导入前校验格式与引用完整性），覆盖标签、计时模板与重复系列。
- WebDAV 远程备份与多设备同步，支持同步冲突处理。
- WebDAV 手动同步入口：已配置时各主要页面显示统一同步按钮，同步中去重；启动与返回前台仍会自动同步。
- WebDAV 密码保存在 Android 安全存储（Keystore 加密），不写入备份文件。

### 个性化

- 两套文案风格：**简约理性**（Minimal）与 **摆烂文学**（Lazy），切换会同时更改桌面图标与名称。
- 六套预设配色（青瓷 / 薄荷 / 天青 / 暖杏 / 藤紫 / 石墨）与自定义主题色。
- 浅色 / 深色 / 跟随系统。
- 全站统一的动效规范：页面切换淡入、底部导航滑块、列表错峰入场、按压反馈（卡片缩放、行按压叠色）、图表与进度生长，时长与曲线集中在 `lib/app/theme/app_motion.dart`；系统开启「减少动态效果」后全部动效自动关闭，布局不受影响。

### 通知说明

- 计时运行中在通知栏挂一条常驻通知，锁屏可见性遵循系统与用户设置。
- 计时结束（倒计时归零、番茄钟各阶段结束）与计划提醒（开始前 / 到期）会发一条普通通知栏通知，留存到用户点开或划掉为止。
- 应用在前台时另有应用内轻量提示，避免打扰。
- **本版本不做 Heads-up 悬浮横幅，也不做到点震动**：各厂商 ROM 对横幅与马达的限制差异过大，经评估后决定不实现，也不申请悬浮窗权限或绕过系统通知设置。具体结论见开发报告第十五节。

---

## 技术栈

- **Flutter / Dart**（Flutter 3.50.1，Dart SDK ^3.14.0），Material 3。
- **sqflite**：业务数据本地存储，数据库版本 4，带版本迁移与半迁移自愈。
- **shared_preferences**：外观偏好等轻量配置。
- **crypto**：WebDAV Digest 认证摘要与哈希。
- **file_picker**：备份文件的导入导出。
- **Android 原生（Kotlin）**：前台计时服务（`specialUse`）、通知渠道与通知构建、`AlarmManager` 定时、桌面小组件（`RemoteViews`）、Keystore 加密存储。
- **Repository 数据层**：页面只依赖仓储接口，SQLite 与内存镜像分离。
- **自动化测试**：Flutter 单元 / Widget 测试，以及 Android instrumentation 测试（小组件布局与状态解析）。

外部依赖只有上面这些，没有引入状态管理框架、路由框架或图表库，界面与绘制均为项目内实现。

---

## 开发环境

```powershell
flutter pub get
flutter analyze
flutter test
flutter run
```

Release 构建（单 ABI + 混淆 + 体积校验）：

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_release.ps1
```

产物路径：`build/app/outputs/flutter-apk/app-release.apk`（arm64-v8a）。

签名配置不随仓库分发：把 `android/key.properties.example` 复制为 `android/key.properties` 并填入自己的 keystore 信息即可。

---

## 项目结构

```text
lib/
  app/            应用入口、导航、主题、文案体系（两套）
  data/           数据库、仓储实现、备份、同步
  features/       按功能划分：home / timer / plans / tasks / quadrants /
                  inbox / statistics / settings / sync / notifications
  shared/         模型、工具与通用组件
android/app/src/main/kotlin/com/cantfocus/mobile/
                  前台服务、通知、闹钟、桌面小组件、安全存储
docs/             开发报告、动效审计与展示截图
tool/             发布构建脚本
test/             单元与 Widget 测试
```

---

## 本地数据与隐私

- 数据默认只存放在本机，不要求注册 FocusFlow 账号。
- 只有在你主动配置 WebDAV 并触发同步后，数据才会发送到你自己填写的服务器。
- 仓库中不包含任何个人数据、数据库文件、备份文件、签名密钥或测试凭据。
- 卸载应用或清除应用数据会导致本地数据丢失，建议定期导出备份。

---

## 已知问题

- 长时间灭屏的定量耗电对照测试尚未完成。实现层面已确认：未申请 `WAKE_LOCK`、未持有 Partial Wake Lock、走时使用系统 `Chronometer`、不每秒重建通知、无常驻后台轮询，因此不做「完全不耗电」的承诺。
- Android 通知的最终呈现受系统权限与厂商策略影响：渠道重要性可能被 ROM 从 `IMPORTANCE_HIGH` 压到 `DEFAULT`，勿扰模式、省电策略、后台冻结也会影响投递。应用不尝试绕过这些设置。
- 本版本不实现 Heads-up 悬浮横幅与到点震动（见上方「通知说明」）。

详细结论见 [V1.1.1 开发报告](docs/开发报告-V1.1.1.md) 与 [V1.1.0 开发报告](docs/开发报告-V1.1.0.md)。

---

## 版本与文档

| 版本 | 说明 |
| --- | --- |
| V1.1.2 | 四象限支持今天 / 本周 / 本月切换，按范围过滤计划并把已完成沉到末尾；修复历史计划一直挂在当天格子里 |
| V1.1.1 | 计划创建时自主选择四象限归类（默认不加入），重复计划在四象限中只展示当天实例；全站动效统一并支持「减少动态效果」 |
| V1.1.0 | 重复计划、标签与归档、计时模板、计划提醒、全屏日历（月 / 周 / 三天）、日历直接编辑、WebDAV 手动同步入口、平板适配 |
| V1.0.0 | 通知栏计时、桌面小组件、WebDAV 同步、响应式布局 |
| V0.6.0 | 统计增强与数据管理 |
| V0.5.0 | 数据层重写、主题与品牌 |
| V0.4.0 | 任务管理与连续执行 |

V0.5.0 及更早版本的开发报告为本地留存，不随仓库分发。

开发报告：

- [V1.1.1](docs/开发报告-V1.1.1.md)（当前版本）
- [V1.1.0](docs/开发报告-V1.1.0.md)
- [V1.0.0](docs/开发报告-V1.0.0.md)

动效规范与审计：[UI 动效审计与统一规范](docs/design/ui-animation-audit.md)。

变更记录见 [CHANGELOG.md](CHANGELOG.md)。

---

## 独立性声明

FocusFlow 是独立开发的开源时间管理应用，与其他番茄钟或时间管理软件没有官方关联，也不使用任何第三方软件的商标、Logo 或品牌元素。

---

## 开发与维护

- [Zheminato](https://github.com/Zheminato)：项目原作者，负责 Android 端开发与维护。
- [wl151](https://github.com/wl151)：负责 Windows 端开发与维护。

---

## 许可

本仓库采用 [MIT License](LICENSE) 开源，完整条款见该文件。
